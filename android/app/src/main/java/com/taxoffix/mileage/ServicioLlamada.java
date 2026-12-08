package com.taxoffix.mileage;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;
import android.util.Log;
import androidx.core.app.NotificationCompat;
import androidx.core.app.Person;
import androidx.core.app.ServiceCompat;
import androidx.core.content.ContextCompat;

/**
 * Mantiene viva una llamada o reunión al salir de la app o apagar la pantalla. Sin un servicio en primer
 * plano de tipo micrófono, Android silencia el micrófono y congela la app a los pocos segundos.
 * Lo arranca y lo detiene {@link LlamadaEnCursoPlugin}, siempre con la app a la vista.
 */
public class ServicioLlamada extends Service {

    static final String EXTRA_TITULO = "titulo";
    static final String ACCION_COLGAR = "com.taxoffix.mileage.COLGAR";
    private static final String CANAL = "llamada_en_curso";
    private static final int ID_AVISO = 4201;
    /** Tope de seguridad: ninguna llamada debe dejar el procesador despierto más que esto. */
    private static final long TOPE_MS = 4 * 60 * 60 * 1000L;

    /** Hay una llamada o reunión en curso: otra entrante no debe sonar encima. */
    static volatile boolean activo;

    private PowerManager.WakeLock despierto;
    private long inicio;

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if (ACCION_COLGAR.equals(intent.getAction())) {
            LlamadaEnCursoPlugin.pedirColgar();
            // Servicio recién creado por un aviso viejo: ya no hay llamada que mantener
            if (inicio == 0) stopSelf();
            return START_NOT_STICKY;
        }
        if (inicio == 0) inicio = System.currentTimeMillis();
        try {
            int tipo = 0;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) tipo = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK;
            if (
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
            ) tipo |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE;
            ServiceCompat.startForeground(this, ID_AVISO, aviso(intent.getStringExtra(EXTRA_TITULO)), tipo);
        } catch (RuntimeException e) {
            // Android no lo permitió (app ya oculta): la llamada sigue igual mientras la app esté abierta
            Log.w("ServicioLlamada", "Sin servicio en primer plano", e);
            stopSelf();
            return START_NOT_STICKY;
        }
        activo = true;
        if (despierto == null) {
            despierto = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "taxoffix:llamada");
            despierto.acquire(TOPE_MS);
        }
        return START_NOT_STICKY;
    }

    private Notification aviso(String titulo) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel canal = new NotificationChannel(CANAL, "Llamada en curso", NotificationManager.IMPORTANCE_DEFAULT);
            canal.setDescription("Se muestra mientras hablas con tu oficina");
            canal.setSound(null, null);
            canal.enableVibration(false);
            getSystemService(NotificationManager.class).createNotificationChannel(canal);
        }
        String nombre = titulo == null || titulo.trim().isEmpty() ? "Tu oficina" : titulo;
        PendingIntent abrir = PendingIntent.getActivity(
            this,
            0,
            new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );
        PendingIntent colgar = PendingIntent.getService(
            this,
            1,
            new Intent(this, ServicioLlamada.class).setAction(ACCION_COLGAR),
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );
        return new NotificationCompat.Builder(this, CANAL)
            .setSmallIcon(R.drawable.ic_llamada)
            .setContentTitle(nombre)
            .setContentText("Llamada en curso")
            .setContentIntent(abrir)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setOngoing(true)
            .setSilent(true)
            .setWhen(inicio)
            .setColor(0xFF1466FF)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setStyle(NotificationCompat.CallStyle.forOngoingCall(new Person.Builder().setName(nombre).setImportant(true).build(), colgar))
            .build();
    }

    @Override
    public void onDestroy() {
        activo = false;
        if (despierto != null && despierto.isHeld()) despierto.release();
        despierto = null;
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
