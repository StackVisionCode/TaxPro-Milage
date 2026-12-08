package com.taxoffix.mileage;

import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.os.PowerManager;
import android.provider.Settings;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.lang.ref.WeakReference;

/** Puente de la web con {@link ServicioRecorrido}. Cerrar la pantalla web no detiene la grabación. */
@CapacitorPlugin(name = "RecorridoEnCurso")
public class RecorridoEnCursoPlugin extends Plugin {

    private static final int MAXIMO_PUNTOS = 1000;
    private static WeakReference<RecorridoEnCursoPlugin> actual = new WeakReference<>(null);
    private PluginCall arranque;

    @Override
    public void load() {
        actual = new WeakReference<>(this);
    }

    @PluginMethod
    public void empezar(PluginCall call) {
        String viaje = call.getString("viaje");
        if (viaje == null) {
            call.reject("Falta el viaje");
            return;
        }
        if (!ServicioRecorrido.hayPermiso(getContext())) {
            call.reject("Activa la ubicación precisa para registrar tus millas.");
            return;
        }
        synchronized (this) {
            if (arranque != null) arranque.reject("Reemplazado por otro inicio");
            arranque = call;
        }
        AlmacenRecorrido.de(getContext()).empezar(viaje, Math.max(0, call.getInt("minutosParada", 0)));
        try {
            getContext().startService(intento());
        } catch (IllegalStateException e) {
            responder(false);
        }
    }

    @PluginMethod
    public void detener(PluginCall call) {
        getContext().stopService(intento());
        call.resolve();
    }

    /** `activo`: se está grabando. `termino`: hora en que el viaje acabó solo, 0 si no. */
    @PluginMethod
    public void estado(PluginCall call) {
        AlmacenRecorrido almacen = AlmacenRecorrido.de(getContext());
        String viaje = almacen.viaje();
        JSObject estado = new JSObject();
        estado.put("viaje", viaje == null ? "" : viaje);
        estado.put("activo", viaje != null && viaje.equals(ServicioRecorrido.viajeActivo()));
        estado.put("termino", almacen.termino());
        PowerManager energia = getContext().getSystemService(PowerManager.class);
        estado.put("sinRestricciones", energia.isIgnoringBatteryOptimizations(getContext().getPackageName()));
        call.resolve(estado);
    }

    @PluginMethod
    public void puntos(PluginCall call) {
        int limite = Math.min(MAXIMO_PUNTOS, Math.max(1, call.getInt("limite", MAXIMO_PUNTOS)));
        JSObject respuesta = new JSObject();
        respuesta.put("puntos", AlmacenRecorrido.de(getContext()).puntos(call.getString("viaje", ""), call.getData().optLong("desde", 0), limite));
        call.resolve(respuesta);
    }

    @PluginMethod
    public void borrar(PluginCall call) {
        AlmacenRecorrido.de(getContext()).borrar(call.getString("viaje", ""));
        call.resolve();
    }

    /** Lista general de optimización de batería: no necesita permiso ni pide la exención directa. */
    @PluginMethod
    public void abrirAjustesBateria(PluginCall call) {
        try {
            getActivity().startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
            call.resolve();
        } catch (ActivityNotFoundException e) {
            call.reject("Este teléfono no tiene esa pantalla", e);
        }
    }

    static void arranco(boolean grabando) {
        RecorridoEnCursoPlugin plugin = actual.get();
        if (plugin != null) plugin.responder(grabando);
    }

    static void avisarCambio() {
        RecorridoEnCursoPlugin plugin = actual.get();
        if (plugin != null) plugin.notifyListeners("cambio", new JSObject());
    }

    private synchronized void responder(boolean grabando) {
        if (arranque == null) return;
        if (grabando) arranque.resolve();
        else arranque.reject("No se pudo iniciar el registro del recorrido.");
        arranque = null;
    }

    private Intent intento() {
        return new Intent(getContext(), ServicioRecorrido.class);
    }
}
