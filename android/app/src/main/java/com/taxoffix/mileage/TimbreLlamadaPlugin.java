package com.taxoffix.mileage;

import android.app.NotificationManager;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.lang.ref.WeakReference;

/** Puente de la web con {@link Timbre}. Evento "respuesta": aceptar, rechazar, mostrar o terminada. Evento "bloqueo". */
@CapacitorPlugin(name = "TimbreLlamada")
public class TimbreLlamadaPlugin extends Plugin {

    private static WeakReference<TimbreLlamadaPlugin> vivo = new WeakReference<>(null);
    /** La última contestada: se puede cancelar mientras la app conecta. */
    private static String contestada;

    @Override
    public void load() {
        vivo = new WeakReference<>(this);
        entregar(false);
    }

    /** Cuenta abierta en la app: solo suenan sus llamadas. Sin datos, no suena ninguna. */
    @PluginMethod
    public void cuenta(PluginCall call) {
        Timbre.guardarCuenta(getContext(), call.getString("tenantId"), call.getString("userId"));
        LlamadaEntrante sonando = Timbre.actual();
        if (call.getString("userId") == null && sonando != null) Timbre.parar(getContext(), sonando.id, Timbre.PERDIDA);
        call.resolve();
    }

    @PluginMethod
    public void oficina(PluginCall call) {
        Timbre.guardarNombreOficina(getContext(), call.getString("nombre"));
        call.resolve();
    }

    /** Teléfono bloqueado: la web ya muestra la llamada y se puede quitar la tapa. */
    @PluginMethod
    public void llamadaVisible(PluginCall call) {
        enLaApp(MainActivity::llamadaVisible);
        call.resolve();
    }

    /** Teléfono bloqueado: terminó la llamada y vuelve el bloqueo. */
    @PluginMethod
    public void soltarBloqueo(PluginCall call) {
        String mensaje = call.getString("mensaje");
        enLaApp((app) -> app.soltar(mensaje));
        call.resolve();
    }

    @PluginMethod
    public void desbloquear(PluginCall call) {
        enLaApp((app) -> app.desbloquear(call::resolve, () -> call.reject("No se desbloqueó el teléfono")));
    }

    private interface Accion {
        void en(MainActivity app);
    }

    private void enLaApp(Accion accion) {
        MainActivity app = (MainActivity) getActivity();
        app.runOnUiThread(() -> accion.en(app));
    }

    @PluginMethod
    public void sonar(PluginCall call) {
        String callId = call.getString("callId");
        if (!LlamadaEntrante.esId(callId)) {
            call.reject("Llamada no válida");
            return;
        }
        // La que ya suena por el push trae el vencimiento exacto del servidor
        LlamadaEntrante sonando = Timbre.actual();
        if (sonando == null || !sonando.id.equalsIgnoreCase(callId))
            Timbre.sonar(
                getContext(),
                new LlamadaEntrante(callId, Boolean.TRUE.equals(call.getBoolean("video")), LlamadaEntrante.TOPE_MS)
            );
        call.resolve();
    }

    @PluginMethod
    public void parar(PluginCall call) {
        String callId = call.getString("callId");
        if (callId != null) Timbre.parar(getContext(), callId, "accepted");
        call.resolve();
    }

    @PluginMethod
    public void estado(PluginCall call) {
        call.resolve(new JSObject().put("pantallaCompleta", puedePantallaCompleta()));
    }

    /** Android 14 o más: ajuste que deja ver la llamada con el teléfono bloqueado. */
    @PluginMethod
    public void abrirAjuste(PluginCall call) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            try {
                getActivity()
                    .startActivity(
                        new Intent(
                            Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                            Uri.parse("package:" + getContext().getPackageName())
                        )
                    );
            } catch (ActivityNotFoundException e) {
                call.reject("Este teléfono no tiene ese ajuste", e);
                return;
            }
        }
        call.resolve();
    }

    private boolean puedePantallaCompleta() {
        return (
            Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
            getContext().getSystemService(NotificationManager.class).canUseFullScreenIntent()
        );
    }

    @Override
    protected void handleOnStart() {
        Timbre.alCambiarVista(getContext(), true);
        LlamadaEntrante sonando = Timbre.actual();
        if (sonando != null) avisar(sonando.id, sonando.video, "mostrar");
    }

    @Override
    protected void handleOnResume() {
        // Aceptar necesita la app a la vista: antes no hay micrófono
        entregar(true);
    }

    @Override
    protected void handleOnStop() {
        Timbre.alCambiarVista(getContext(), false);
    }

    @Override
    protected void handleOnDestroy() {
        if (vivo.get() == this) vivo.clear();
    }

    static void entregarRechazo() {
        TimbreLlamadaPlugin plugin = vivo.get();
        if (plugin != null) plugin.entregar(false);
    }

    static void avisarBloqueo(boolean bloqueado) {
        TimbreLlamadaPlugin plugin = vivo.get();
        if (plugin != null) plugin.notifyListeners("bloqueo", new JSObject().put("activo", bloqueado), true);
    }

    static void recordarContestada(String callId) {
        contestada = callId;
    }

    static void cancelarContestada() {
        Timbre.descartarRespuesta();
        TimbreLlamadaPlugin plugin = vivo.get();
        if (plugin != null && contestada != null) plugin.avisar(contestada, false, Timbre.RECHAZAR);
    }

    static void avisarFin(String callId) {
        TimbreLlamadaPlugin plugin = vivo.get();
        if (plugin != null) plugin.avisar(callId, false, "terminada");
    }

    private void entregar(boolean incluyeAceptar) {
        Timbre.Respuesta respuesta = Timbre.tomarRespuesta(incluyeAceptar);
        if (respuesta != null) avisar(respuesta.callId, respuesta.video, respuesta.accion);
    }

    private void avisar(String callId, boolean video, String accion) {
        // Retenido: con la app recién abierta, la web todavía no escucha
        JSObject datos = new JSObject().put("callId", callId).put("video", video).put("accion", accion);
        notifyListeners("respuesta", datos.put("oficina", Timbre.nombreOficina(getContext())), true);
    }
}
