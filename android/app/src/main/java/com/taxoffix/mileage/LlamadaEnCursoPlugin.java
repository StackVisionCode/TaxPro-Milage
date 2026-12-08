package com.taxoffix.mileage;

import android.content.Intent;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.lang.ref.WeakReference;

/** Puente de la web con {@link ServicioLlamada}: empezar, terminar y el botón "Colgar" del aviso. */
@CapacitorPlugin(name = "LlamadaEnCurso")
public class LlamadaEnCursoPlugin extends Plugin {

    private static WeakReference<LlamadaEnCursoPlugin> actual = new WeakReference<>(null);

    @Override
    public void load() {
        actual = new WeakReference<>(this);
    }

    @PluginMethod
    public void empezar(PluginCall call) {
        Intent intent = new Intent(getContext(), ServicioLlamada.class).putExtra(ServicioLlamada.EXTRA_TITULO, call.getString("titulo"));
        try {
            // `startService` y no `startForegroundService`: la app está a la vista, y así colgar enseguida no
            // puede provocar el cierre forzoso por no haber llegado a `startForeground`
            getContext().startService(intent);
            call.resolve();
        } catch (IllegalStateException e) {
            call.reject("La app no está a la vista", e);
        }
    }

    @PluginMethod
    public void terminar(PluginCall call) {
        detener();
        call.resolve();
    }

    static void pedirColgar() {
        LlamadaEnCursoPlugin plugin = actual.get();
        if (plugin != null) plugin.notifyListeners("colgar", new JSObject());
    }

    private void detener() {
        getContext().stopService(new Intent(getContext(), ServicioLlamada.class));
    }

    @Override
    protected void handleOnDestroy() {
        // Sin la pantalla web no hay llamada
        if (actual.get() == this) detener();
    }
}
