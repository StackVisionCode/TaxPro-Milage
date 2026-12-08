package com.taxoffix.mileage;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.database.sqlite.SQLiteException;
import android.location.Location;
import android.location.LocationManager;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.util.Log;
import androidx.annotation.NonNull;
import androidx.core.app.NotificationCompat;
import androidx.core.app.ServiceCompat;
import androidx.core.content.ContextCompat;
import androidx.core.location.LocationListenerCompat;
import androidx.core.location.LocationManagerCompat;
import androidx.core.location.LocationRequestCompat;

/**
 * Graba la ruta de un recorrido con la pantalla apagada, otra app delante o la app cerrada. Guarda cada
 * posición en {@link AlmacenRecorrido}; la web las recoge cuando está despierta. Lo arranca
 * {@link RecorridoEnCursoPlugin} con la app a la vista: así basta el permiso "mientras se usa".
 */
public class ServicioRecorrido extends Service implements LocationListenerCompat {

    private static final String TAG = "ServicioRecorrido";
    private static final String CANAL = "recorrido_en_curso";
    private static final String CANAL_AVISOS = "recorrido_avisos";
    private static final int ID_EN_CURSO = 4301;
    private static final int ID_AVISO = 4302;
    private static final long INTERVALO_MS = 3_000;
    private static final long REVISION_MS = 60_000;
    private static final long DESPIERTO_MS = 10 * 60_000L;
    /** Tope de seguridad: nadie conduce un día entero sin cerrar el viaje. */
    private static final long TOPE_MS = 24 * 60 * 60_000L;

    private static volatile String viajeActivo;

    private final Handler principal = new Handler(Looper.getMainLooper());
    private HandlerThread hilo;
    private Handler trabajo;
    private LocationManager ubicacion;
    private PowerManager.WakeLock despierto;
    private DetectorParada detector;
    private boolean esperando;
    private volatile String viaje;
    private long inicio;

    /** Viaje que se está grabando ahora mismo, o null. */
    static String viajeActivo() {
        return viajeActivo;
    }

    static boolean hayPermiso(Context contexto) {
        return (
            ContextCompat.checkSelfPermission(contexto, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        );
    }

    @Override
    public void onCreate() {
        super.onCreate();
        hilo = new HandlerThread("recorrido");
        hilo.start();
        trabajo = new Handler(hilo.getLooper());
        ubicacion = getSystemService(LocationManager.class);
    }

    /** Con `intent` null Android relanzó el servicio tras cerrarlo: se sigue con el viaje guardado. */
    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        AlmacenRecorrido almacen = AlmacenRecorrido.de(this);
        String pedido = almacen.viaje();
        if (pedido == null || almacen.termino() > 0) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if (pedido.equals(viaje)) {
            RecorridoEnCursoPlugin.arranco(true);
            return START_STICKY;
        }
        soltar();
        boolean grabando = false;
        try {
            int tipo = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ? ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION : 0;
            inicio = System.currentTimeMillis();
            ServiceCompat.startForeground(this, ID_EN_CURSO, avisoEnCurso(hayUbicacion()), tipo);
            grabando = hayPermiso(this);
        } catch (RuntimeException e) {
            // Android no deja usar la ubicación si relanza el servicio con la app oculta
            Log.w(TAG, "Sin servicio en primer plano", e);
        }
        if (!grabando) {
            if (intent == null) avisar("Se interrumpió tu recorrido", "Abre TaxOffix para continuar registrando tus millas.");
            RecorridoEnCursoPlugin.arranco(false);
            stopSelf();
            return START_NOT_STICKY;
        }
        viaje = pedido;
        viajeActivo = pedido;
        detector = new DetectorParada(almacen.minutosParada(), SystemClock.elapsedRealtime());
        esperando = false;
        almacen.continuar();
        despierto = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "taxoffix:recorrido");
        despierto.setReferenceCounted(false);
        despierto.acquire(DESPIERTO_MS);
        escuchar();
        trabajo.postDelayed(this::revisar, REVISION_MS);
        getSystemService(NotificationManager.class).cancel(ID_AVISO);
        RecorridoEnCursoPlugin.arranco(true);
        return START_STICKY;
    }

    @SuppressLint("MissingPermission") // comprobado en `hayPermiso`
    private void escuchar() {
        LocationRequestCompat peticion = new LocationRequestCompat.Builder(INTERVALO_MS)
            .setQuality(LocationRequestCompat.QUALITY_HIGH_ACCURACY)
            .build();
        LocationManagerCompat.requestLocationUpdates(ubicacion, proveedor(), peticion, trabajo::post, this);
    }

    /** El combinado del sistema (satélites, redes y sensores) aguanta mejor túneles y edificios. */
    private String proveedor() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && ubicacion.hasProvider(LocationManager.FUSED_PROVIDER)) {
            return LocationManager.FUSED_PROVIDER;
        }
        return LocationManager.GPS_PROVIDER;
    }

    @Override
    public void onLocationChanged(@NonNull Location posicion) {
        String actual = viaje;
        if (actual == null || !posicion.hasAccuracy()) return;
        try {
            AlmacenRecorrido.de(this).agregar(actual, posicion);
        } catch (SQLiteException e) {
            // Sin espacio en el teléfono: se pierde este punto, no el recorrido
            Log.w(TAG, "No se guardó una posición", e);
        }
        despierto.acquire(DESPIERTO_MS);
        detector.registrar(
            posicion.getElapsedRealtimeNanos() / 1_000_000,
            posicion.getLatitude(),
            posicion.getLongitude(),
            posicion.getAccuracy(),
            posicion.hasSpeed() ? posicion.getSpeed() : 0
        );
        if (terminarSiParo()) return;
        seguirEspera();
        RecorridoEnCursoPlugin.avisarCambio();
    }

    private void seguirEspera() {
        if (esperando == detector.enEspera()) return;
        esperando = !esperando;
        if (esperando) {
            AlmacenRecorrido.de(this).retener();
            avisar("¿Ya llegaste?", "Tu recorrido sigue abierto. Si vuelves a arrancar continúa; si no, se cierra solo.");
        } else {
            AlmacenRecorrido.de(this).continuar();
            getSystemService(NotificationManager.class).cancel(ID_AVISO);
        }
    }

    @Override
    public void onProviderDisabled(@NonNull String proveedor) {
        actualizarAviso();
    }

    @Override
    public void onProviderEnabled(@NonNull String proveedor) {
        actualizarAviso();
    }

    private void revisar() {
        if (viaje == null || terminarSiParo()) return;
        trabajo.postDelayed(this::revisar, REVISION_MS);
    }

    private boolean terminarSiParo() {
        long ahora = SystemClock.elapsedRealtime();
        boolean tope = System.currentTimeMillis() - inicio >= TOPE_MS;
        if (!tope && !detector.termino(ahora)) return false;
        AlmacenRecorrido.de(this).terminar(System.currentTimeMillis() - (ahora - detector.ultimoMovimiento()));
        avisar("Recorrido terminado", "Tu vehículo lleva un rato detenido. Toca para ver tus millas.");
        soltar();
        principal.post(this::stopSelf);
        RecorridoEnCursoPlugin.avisarCambio();
        return true;
    }

    private boolean hayUbicacion() {
        return LocationManagerCompat.isLocationEnabled(ubicacion);
    }

    private void actualizarAviso() {
        if (viaje != null) getSystemService(NotificationManager.class).notify(ID_EN_CURSO, avisoEnCurso(hayUbicacion()));
    }

    private Notification avisoEnCurso(boolean conUbicacion) {
        canal(CANAL, "Recorrido en curso", NotificationManager.IMPORTANCE_LOW);
        return base(CANAL)
            .setContentTitle(conUbicacion ? "Recorrido en curso" : "La ubicación está apagada")
            .setContentText(conUbicacion ? "Registrando tus millas. Toca para abrir." : "Enciéndela para seguir registrando tus millas.")
            .setOngoing(true)
            .setSilent(true)
            .setWhen(inicio)
            .setUsesChronometer(true)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build();
    }

    private void avisar(String titulo, String texto) {
        canal(CANAL_AVISOS, "Avisos de recorridos", NotificationManager.IMPORTANCE_DEFAULT);
        Notification aviso = base(CANAL_AVISOS).setContentTitle(titulo).setContentText(texto).setAutoCancel(true).build();
        getSystemService(NotificationManager.class).notify(ID_AVISO, aviso);
    }

    private NotificationCompat.Builder base(String canal) {
        PendingIntent abrir = PendingIntent.getActivity(
            this,
            2,
            new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );
        return new NotificationCompat.Builder(this, canal)
            .setSmallIcon(R.drawable.ic_recorrido)
            .setContentIntent(abrir)
            .setColor(0xFF1466FF);
    }

    private void canal(String id, String nombre, int importancia) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        getSystemService(NotificationManager.class).createNotificationChannel(new NotificationChannel(id, nombre, importancia));
    }

    private void soltar() {
        viaje = null;
        viajeActivo = null;
        LocationManagerCompat.removeUpdates(ubicacion, this);
        trabajo.removeCallbacksAndMessages(null);
        if (despierto != null && despierto.isHeld()) despierto.release();
    }

    @Override
    public void onDestroy() {
        soltar();
        hilo.quitSafely();
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
