package com.taxoffix.mileage;

import android.Manifest;
import android.app.KeyguardManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.TextView;
import androidx.core.content.ContextCompat;
import com.getcapacitor.BridgeActivity;
import java.lang.ref.WeakReference;

/**
 * Una llamada contestada con el teléfono bloqueado se ve encima del bloqueo, y nada más que la llamada: una tapa
 * cubre la app hasta que la web avisa que la llamada ya está en pantalla, y vuelve al colgar.
 */
public class MainActivity extends BridgeActivity {

    private static final long ESPERA_MS = 45_000L;
    private static final long DESPEDIDA_MS = 1400L;
    private static final int REVISIONES = 25;

    /** Solo lo enciende la pantalla de llamada. No viaja en el Intent: otra app podría abrir esta encima del bloqueo. */
    private static boolean sobreBloqueo;
    private static WeakReference<MainActivity> viva = new WeakReference<>(null);

    private final Handler principal = new Handler(Looper.getMainLooper());
    private final Handler revision = new Handler(Looper.getMainLooper());
    private View tapa;
    private BroadcastReceiver alDesbloquear;
    private boolean despidiendo;

    /** Sin micrófono o sin sesión guardada hay que desbloquear: Android no pide permisos encima del bloqueo. */
    static boolean puedeSinDesbloquear(Context context, boolean video) {
        return (
            SesionSeguraPlugin.hay(context) &&
            concedido(context, Manifest.permission.RECORD_AUDIO) &&
            (!video || concedido(context, Manifest.permission.CAMERA))
        );
    }

    private static boolean concedido(Context context, String permiso) {
        return ContextCompat.checkSelfPermission(context, permiso) == PackageManager.PERMISSION_GRANTED;
    }

    static void contestarSobreBloqueo() {
        sobreBloqueo = true;
        MainActivity app = viva.get();
        if (app != null) app.mostrarSobreBloqueo();
    }

    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(DescargasPlugin.class);
        registerPlugin(LlamadaEnCursoPlugin.class);
        registerPlugin(RecorridoEnCursoPlugin.class);
        registerPlugin(SesionSeguraPlugin.class);
        registerPlugin(TimbreLlamadaPlugin.class);
        // Android recuerda el permiso aunque cierre la app en plena llamada: se quita siempre al empezar
        verseSobreBloqueo(sobreBloqueo);
        super.onCreate(savedInstanceState);
        viva = new WeakReference<>(this);
        if (sobreBloqueo) mostrarSobreBloqueo();
    }

    @Override
    public void onResume() {
        super.onResume();
        revisarDesbloqueo(REVISIONES);
    }

    /** El teléfono tarda un momento en dar por quitado el bloqueo: se vuelve a mirar durante unos segundos. */
    private void revisarDesbloqueo(int veces) {
        revision.removeCallbacksAndMessages(null);
        if (tapa == null) return;
        if (!bloqueado()) desbloqueado();
        else if (veces > 0) revision.postDelayed(() -> revisarDesbloqueo(veces - 1), 200);
    }

    @Override
    public void onDestroy() {
        principal.removeCallbacksAndMessages(null);
        revision.removeCallbacksAndMessages(null);
        dejarDeEsperarDesbloqueo();
        if (viva.get() == this) {
            viva.clear();
            sobreBloqueo = false;
        }
        super.onDestroy();
    }

    private void mostrarSobreBloqueo() {
        principal.removeCallbacksAndMessages(null);
        despidiendo = false;
        tapar("Conectando…", true);
        verseSobreBloqueo(true);
        esperarDesbloqueo();
        TimbreLlamadaPlugin.avisarBloqueo(true);
        principal.postDelayed(() -> soltar("No se pudo conectar la llamada"), ESPERA_MS);
    }

    /** La web ya muestra la llamada a pantalla completa. */
    void llamadaVisible() {
        if (!sobreBloqueo || despidiendo) return;
        principal.removeCallbacksAndMessages(null);
        tapa.setVisibility(View.GONE);
    }

    /** Terminó la llamada: se tapa la app, se dice cómo acabó y vuelve el bloqueo. */
    void soltar(String mensaje) {
        if (!sobreBloqueo) return;
        if (despidiendo) {
            if (mensaje != null) tapar(mensaje, false);
            return;
        }
        despidiendo = true;
        principal.removeCallbacksAndMessages(null);
        tapar(mensaje == null ? "Llamada terminada" : mensaje, false);
        principal.postDelayed(this::volverAlBloqueo, DESPEDIDA_MS);
    }

    private void volverAlBloqueo() {
        if (!bloqueado()) {
            desbloqueado();
            return;
        }
        // La tapa se queda puesta hasta que se desbloquee el teléfono
        sobreBloqueo = false;
        verseSobreBloqueo(false);
        moveTaskToBack(true);
    }

    void desbloquear(Runnable listo, Runnable cancelado) {
        if (!bloqueado() || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            listo.run();
            return;
        }
        getSystemService(KeyguardManager.class).requestDismissKeyguard(
            this,
            new KeyguardManager.KeyguardDismissCallback() {
                @Override
                public void onDismissSucceeded() {
                    desbloqueado();
                    listo.run();
                }

                @Override
                public void onDismissCancelled() {
                    cancelado.run();
                }

                @Override
                public void onDismissError() {
                    cancelado.run();
                }
            }
        );
    }

    /** Desde aquí es la app de siempre; si el teléfono se vuelve a bloquear, la llamada sigue detrás. */
    private void desbloqueado() {
        if (tapa == null) return;
        principal.removeCallbacksAndMessages(null);
        sobreBloqueo = false;
        despidiendo = false;
        verseSobreBloqueo(false);
        dejarDeEsperarDesbloqueo();
        ((ViewGroup) tapa.getParent()).removeView(tapa);
        tapa = null;
        TimbreLlamadaPlugin.avisarBloqueo(false);
    }

    private void tapar(String texto, boolean conColgar) {
        if (tapa == null) {
            tapa = getLayoutInflater().inflate(R.layout.tapa_llamada, null);
            addContentView(tapa, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            tapa.findViewById(R.id.tapa_colgar).setOnClickListener(v -> {
                TimbreLlamadaPlugin.cancelarContestada();
                soltar("Llamada rechazada");
            });
        }
        ((TextView) tapa.findViewById(R.id.tapa_nombre)).setText(Timbre.nombreOficina(this));
        ((TextView) tapa.findViewById(R.id.tapa_estado)).setText(texto);
        tapa.findViewById(R.id.tapa_colgar).setVisibility(conColgar ? View.VISIBLE : View.INVISIBLE);
        tapa.setVisibility(View.VISIBLE);
        tapa.bringToFront();
    }

    private boolean bloqueado() {
        return getSystemService(KeyguardManager.class).isKeyguardLocked();
    }

    private void verseSobreBloqueo(boolean si) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) setShowWhenLocked(si);
        else if (si) getWindow().addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED);
        else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED);
    }

    private void esperarDesbloqueo() {
        if (alDesbloquear != null) return;
        alDesbloquear = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                revisarDesbloqueo(REVISIONES);
            }
        };
        // Lo manda la interfaz del sistema, que cuenta como otra app; nadie más puede enviarlo
        ContextCompat.registerReceiver(this, alDesbloquear, new IntentFilter(Intent.ACTION_USER_PRESENT), ContextCompat.RECEIVER_EXPORTED);
    }

    private void dejarDeEsperarDesbloqueo() {
        if (alDesbloquear != null) unregisterReceiver(alDesbloquear);
        alDesbloquear = null;
    }
}
