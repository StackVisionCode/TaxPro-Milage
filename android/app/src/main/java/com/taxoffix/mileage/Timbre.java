package com.taxoffix.mileage;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.Ringtone;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.os.Vibrator;
import android.util.Log;
import androidx.core.app.NotificationCompat;
import androidx.core.app.Person;
import androidx.core.graphics.drawable.IconCompat;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Único dueño del timbre. Lo encienden el push de Firebase o la web (por el socket) y suena una sola vez por
 * llamada: con la app a la vista pone solo el tono, porque la web ya muestra la llamada; si no, saca el aviso a
 * pantalla completa con {@link LlamadaEntranteActivity}.
 */
final class Timbre {

    static final String ACEPTAR = "aceptar";
    static final String RECHAZAR = "rechazar";
    static final String PERDIDA = "missed";

    /** Lo que eligió la persona fuera de la web, o el fin del timbre. */
    static final class Respuesta {

        final String callId;
        final boolean video;
        final String accion;
        private final long hora = SystemClock.elapsedRealtime();

        Respuesta(String callId, boolean video, String accion) {
            this.callId = callId;
            this.video = video;
            this.accion = accion;
        }
    }

    interface Oyente {
        void alTerminar(String callId, String motivo);
    }

    private static final String CANAL = "llamada_entrante";
    private static final String CANAL_MUDO = "llamada_entrante_silenciada";
    private static final int ID_AVISO = 4401;
    private static final long[] VIBRACION = { 0, 900, 700, 900, 1500 };
    private static final String PREFERENCIAS = "timbre";
    private static final long RESPUESTA_VALIDA_MS = 60_000L;

    private static final Handler PRINCIPAL = new Handler(Looper.getMainLooper());
    /** El aviso de apagar puede llegar antes que el de sonar, o repetirse. */
    private static final Map<String, Boolean> TERMINADAS = new LinkedHashMap<String, Boolean>() {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, Boolean> eldest) {
            return size() > 30;
        }
    };

    private static LlamadaEntrante actual;
    private static long venceEn;
    private static Runnable vencimiento;
    private static boolean silenciada;
    private static boolean appALaVista;
    private static Ringtone tono;
    private static Respuesta pendiente;
    private static Oyente pantalla;

    private Timbre() {}

    // ---------- Cuenta abierta ----------

    static void guardarCuenta(Context context, String oficina, String usuario) {
        SharedPreferences.Editor cambios = preferencias(context).edit().putString("oficina", oficina).putString("usuario", usuario);
        if (oficina == null || !oficina.equals(oficina(context))) cambios.remove("nombreOficina");
        cambios.apply();
    }

    /** Lo da la app con su sesión: el push no lleva nombres. */
    static void guardarNombreOficina(Context context, String nombre) {
        preferencias(context).edit().putString("nombreOficina", nombre).apply();
    }

    static String nombreOficina(Context context) {
        String nombre = preferencias(context).getString("nombreOficina", null);
        return nombre == null || nombre.trim().isEmpty() ? "Tu oficina" : nombre.trim();
    }

    static String oficina(Context context) {
        return preferencias(context).getString("oficina", null);
    }

    static String usuario(Context context) {
        return preferencias(context).getString("usuario", null);
    }

    private static SharedPreferences preferencias(Context context) {
        return context.getSharedPreferences(PREFERENCIAS, Context.MODE_PRIVATE);
    }

    // ---------- Sonar y parar ----------

    static synchronized void sonar(Context context, LlamadaEntrante llamada) {
        // En plena llamada no se interrumpe: la web avisa de la segunda con un aviso normal
        if (TERMINADAS.containsKey(llamada.id) || ServicioLlamada.activo) return;
        if (actual != null && !actual.id.equals(llamada.id)) return;
        boolean nueva = actual == null;
        actual = llamada;
        programarFin(context.getApplicationContext(), llamada);
        if (!nueva) return;
        silenciada = false;
        presentar(context);
    }

    /** `motivo` es el del servidor (accepted, rejected, cancelled, missed) o lo que eligió la persona. */
    static synchronized void parar(Context context, String callId, String motivo) {
        String id = callId.toLowerCase(java.util.Locale.ROOT);
        TERMINADAS.put(id, true);
        if (actual == null || !actual.id.equals(id)) return;
        actual = null;
        if (vencimiento != null) PRINCIPAL.removeCallbacks(vencimiento);
        vencimiento = null;
        callar(context);
        avisos(context).cancel(ID_AVISO);
        PRINCIPAL.post(() -> {
            if (pantalla != null) pantalla.alTerminar(id, motivo);
        });
    }

    /** La persona contestó o rechazó fuera de la web: se apaga aquí y la web termina el trabajo. */
    static synchronized boolean responder(Context context, String callId, String accion) {
        if (actual == null || !actual.id.equals(callId)) return false;
        pendiente = new Respuesta(callId, actual.video, accion);
        parar(context, callId, accion);
        return true;
    }

    static synchronized Respuesta tomarRespuesta(boolean incluyeAceptar) {
        Respuesta respuesta = pendiente;
        if (respuesta == null || (ACEPTAR.equals(respuesta.accion) && !incluyeAceptar)) return null;
        pendiente = null;
        return SystemClock.elapsedRealtime() - respuesta.hora > RESPUESTA_VALIDA_MS ? null : respuesta;
    }

    /** Contestó y se arrepintió antes de que la web recogiera la respuesta. */
    static synchronized void descartarRespuesta() {
        pendiente = null;
    }

    static synchronized void silenciar(Context context) {
        if (actual == null || silenciada) return;
        silenciada = true;
        callar(context);
        if (appALaVista) return;
        // Cambiar el mismo aviso no corta un tono insistente: se quita y vuelve en el canal sin sonido
        avisos(context).cancel(ID_AVISO);
        publicar(context);
    }

    static synchronized LlamadaEntrante actual() {
        return actual;
    }

    static synchronized boolean silenciada() {
        return silenciada;
    }

    static void escuchar(Oyente oyente) {
        pantalla = oyente;
    }

    static void dejarDeEscuchar(Oyente oyente) {
        if (pantalla == oyente) pantalla = null;
    }

    static synchronized void alCambiarVista(Context context, boolean aLaVista) {
        if (appALaVista == aLaVista) return;
        appALaVista = aLaVista;
        if (actual != null) presentar(context);
    }

    private static void programarFin(Context context, LlamadaEntrante llamada) {
        if (vencimiento != null) PRINCIPAL.removeCallbacks(vencimiento);
        venceEn = SystemClock.elapsedRealtime() + llamada.restanteMs;
        vencimiento = () -> {
            parar(context, llamada.id, PERDIDA);
            TimbreLlamadaPlugin.avisarFin(llamada.id);
        };
        PRINCIPAL.postDelayed(vencimiento, llamada.restanteMs);
    }

    private static void presentar(Context context) {
        if (appALaVista) {
            avisos(context).cancel(ID_AVISO);
            if (!silenciada) sonarEnLaApp(context);
        } else {
            callar(context);
            publicar(context);
        }
    }

    // ---------- Con la app a la vista ----------

    private static void sonarEnLaApp(Context context) {
        if (tono != null) return;
        tono = RingtoneManager.getRingtone(context.getApplicationContext(), tonoDelTelefono());
        if (tono != null) {
            tono.setAudioAttributes(atributos());
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) tono.setLooping(true);
            tono.play();
        }
        if (context.getSystemService(AudioManager.class).getRingerMode() != AudioManager.RINGER_MODE_SILENT)
            context.getSystemService(Vibrator.class).vibrate(VIBRACION, 0, atributos());
    }

    private static void callar(Context context) {
        if (tono != null) tono.stop();
        tono = null;
        context.getSystemService(Vibrator.class).cancel();
    }

    private static Uri tonoDelTelefono() {
        return RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE);
    }

    private static AudioAttributes atributos() {
        return new AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build();
    }

    // ---------- Con la app cerrada o detrás ----------

    private static NotificationManager avisos(Context context) {
        return context.getSystemService(NotificationManager.class);
    }

    private static void publicar(Context context) {
        crearCanales(context);
        try {
            avisos(context).notify(ID_AVISO, aviso(context));
        } catch (RuntimeException e) {
            Log.w("Timbre", "Android no mostró la llamada", e);
        }
    }

    private static Notification aviso(Context context) {
        LlamadaEntrante llamada = actual;
        String nombre = nombreOficina(context);
        Person oficina = new Person.Builder()
            .setName(nombre)
            .setIcon(IconCompat.createWithResource(context, R.mipmap.ic_launcher))
            .setImportant(true)
            .build();
        PendingIntent ver = pantalla(context, 0, null);
        NotificationCompat.Builder aviso = new NotificationCompat.Builder(context, silenciada ? CANAL_MUDO : CANAL)
            .setSmallIcon(llamada.video ? R.drawable.ic_videollamada : R.drawable.ic_llamada)
            .setContentTitle(nombre)
            .setContentText(llamada.video ? "Videollamada entrante" : "Llamada entrante")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setColor(0xFF1466FF)
            .setOngoing(true)
            .setShowWhen(false)
            .setTimeoutAfter(Math.max(1, venceEn - SystemClock.elapsedRealtime()))
            .setContentIntent(ver)
            .setFullScreenIntent(ver, true)
            .setStyle(
                NotificationCompat.CallStyle.forIncomingCall(
                    oficina,
                    PendingIntent.getBroadcast(
                        context,
                        1,
                        new Intent(context, RechazarLlamadaReceiver.class).putExtra(LlamadaEntranteActivity.EXTRA_ID, llamada.id),
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
                    ),
                    pantalla(context, 2, ACEPTAR)
                )
                    .setIsVideo(llamada.video)
                    .setAnswerButtonColorHint(0xFF15803D)
                    .setDeclineButtonColorHint(0xFFDC2626)
            );
        // Antes de Android 8 no hay canales: el tono va en el propio aviso
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O && !silenciada)
            aviso.setSound(tonoDelTelefono(), AudioManager.STREAM_RING).setVibrate(VIBRACION);
        Notification lista = aviso.build();
        if (!silenciada) lista.flags |= Notification.FLAG_INSISTENT;
        return lista;
    }

    private static PendingIntent pantalla(Context context, int codigo, String accion) {
        Intent intent = new Intent(context, LlamadaEntranteActivity.class)
            .setAction(accion)
            .putExtra(LlamadaEntranteActivity.EXTRA_ID, actual.id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_USER_ACTION);
        return PendingIntent.getActivity(context, codigo, intent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private static void crearCanales(Context context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationChannel canal = new NotificationChannel(CANAL, "Llamadas de tu oficina", NotificationManager.IMPORTANCE_HIGH);
        canal.setDescription("Suena cuando tu oficina te llama");
        canal.setSound(tonoDelTelefono(), atributos());
        canal.enableVibration(true);
        canal.setVibrationPattern(VIBRACION);
        canal.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
        NotificationChannel mudo = new NotificationChannel(CANAL_MUDO, "Llamada silenciada", NotificationManager.IMPORTANCE_LOW);
        mudo.setDescription("Mantiene la llamada a mano después de silenciar el timbre");
        mudo.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
        avisos(context).createNotificationChannel(canal);
        avisos(context).createNotificationChannel(mudo);
    }
}
