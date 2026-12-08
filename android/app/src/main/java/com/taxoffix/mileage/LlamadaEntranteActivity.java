package com.taxoffix.mileage;

import android.animation.ObjectAnimator;
import android.animation.PropertyValuesHolder;
import android.animation.ValueAnimator;
import android.app.ActivityOptions;
import android.app.KeyguardManager;
import android.content.Intent;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.view.animation.DecelerateInterpolator;
import android.view.animation.PathInterpolator;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.TextView;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.content.ContextCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

/**
 * Llamada entrante con la app cerrada o el teléfono bloqueado. Muestra la oficina, nunca a la persona: cualquiera puede
 * ver esta pantalla. Se contesta sin desbloquear; {@link MainActivity} enseña entonces solo la llamada.
 */
public class LlamadaEntranteActivity extends AppCompatActivity implements Timbre.Oyente {

    static final String EXTRA_ID = "callId";
    private static final long DESPEDIDA_MS = 1400L;
    private static final long RELEVO_MS = 6000L;
    private static final int RECORRIDO_DP = 88;

    private final Handler principal = new Handler(Looper.getMainLooper());
    private String callId;
    private boolean contestando;
    /** Contestada: esta pantalla se queda hasta que la app la tape, para que no asome el bloqueo. */
    private boolean relevando;
    private TextView etiqueta;
    private TextView detalle;
    private TextView silenciar;
    private View botones;
    private OndasView ondas;
    private ObjectAnimator invitacion;

    @Override
    protected void onCreate(Bundle estado) {
        super.onCreate(estado);
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) getWindow().addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED | WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
        );
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView()).setAppearanceLightStatusBars(false);
        setContentView(R.layout.activity_llamada_entrante);

        etiqueta = findViewById(R.id.etiqueta);
        detalle = findViewById(R.id.detalle);
        silenciar = findViewById(R.id.silenciar);
        botones = findViewById(R.id.botones);
        ondas = findViewById(R.id.ondas);
        respetarBordes(findViewById(R.id.contenido));
        findViewById(R.id.raiz).addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol || b - t != ob - ot) v.post(() -> colocarInfinitos(r - l, b - t));
        });

        deslizar(findViewById(R.id.rechazar));
        deslizar(findViewById(R.id.aceptar));
        findViewById(R.id.rechazar).setOnClickListener(v -> rechazar(v));
        findViewById(R.id.aceptar).setOnClickListener(v -> {
            v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
            aceptar();
        });
        silenciar.setOnClickListener(v -> silenciar());
        Timbre.escuchar(this);
        atender(getIntent());
        entrar();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        atender(intent);
    }

    private void atender(Intent intent) {
        LlamadaEntrante llamada = Timbre.actual();
        // Aviso viejo o llamada que terminó mientras se abría la pantalla
        if (llamada == null || !llamada.id.equals(intent.getStringExtra(EXTRA_ID))) {
            finish();
            return;
        }
        principal.removeCallbacksAndMessages(null);
        callId = llamada.id;
        contestando = false;
        relevando = false;
        ((TextView) findViewById(R.id.nombre)).setText(Timbre.nombreOficina(this));
        ImageButton aceptar = findViewById(R.id.aceptar);
        aceptar.setImageResource(llamada.video ? R.drawable.ic_videollamada : R.drawable.ic_llamada);
        aceptar.setContentDescription(llamada.video ? "Contestar con video" : "Contestar");
        mostrarSonando(llamada.video);
        if (Timbre.ACEPTAR.equals(intent.getAction())) aceptar();
    }

    private void mostrarSonando(boolean video) {
        etiqueta.setText(video ? "Videollamada entrante" : "Llamada entrante");
        detalle.setText("TaxOffix");
        findViewById(R.id.aceptar).setTranslationY(0f);
        mostrarControles(true);
        pintarSilenciar();
        if (conAnimaciones()) {
            ondas.empezar();
            invitar();
        }
    }

    // ---------- Acciones ----------

    private void aceptar() {
        if (contestando) return;
        contestando = true;
        Timbre.silenciar(this);
        KeyguardManager bloqueo = getSystemService(KeyguardManager.class);
        LlamadaEntrante llamada = Timbre.actual();
        boolean sinDesbloquear =
            bloqueo.isKeyguardLocked() && llamada != null && MainActivity.puedeSinDesbloquear(this, llamada.video);
        if (sinDesbloquear || !bloqueo.isKeyguardLocked() || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            abrirLlamada(sinDesbloquear);
            return;
        }
        detalle.setText("Desbloquea el teléfono para contestar");
        bloqueo.requestDismissKeyguard(
            this,
            new KeyguardManager.KeyguardDismissCallback() {
                @Override
                public void onDismissSucceeded() {
                    abrirLlamada(false);
                }

                @Override
                public void onDismissCancelled() {
                    volverASonando();
                }

                @Override
                public void onDismissError() {
                    volverASonando();
                }
            }
        );
    }

    private void volverASonando() {
        contestando = false;
        LlamadaEntrante llamada = Timbre.actual();
        if (llamada != null && llamada.id.equals(callId)) mostrarSonando(llamada.video);
    }

    private void abrirLlamada(boolean sobreBloqueo) {
        Timbre.dejarDeEscuchar(this);
        if (!Timbre.responder(this, callId, Timbre.ACEPTAR)) {
            despedir("La llamada ya terminó");
            return;
        }
        TimbreLlamadaPlugin.recordarContestada(callId);
        if (sobreBloqueo) MainActivity.contestarSobreBloqueo();
        Intent app = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        // Antes de Android 8 el desbloqueo lo pide el sistema al salir de esta pantalla
        startActivity(app, sobreBloqueo ? ActivityOptions.makeCustomAnimation(this, 0, 0).toBundle() : null);
        if (!sobreBloqueo) {
            finish();
            return;
        }
        overridePendingTransition(0, 0);
        relevando = true;
        ondas.parar();
        if (invitacion != null) invitacion.cancel();
        mostrarControles(false);
        etiqueta.setText("");
        detalle.setText("Conectando…");
        principal.postDelayed(this::finish, RELEVO_MS);
    }

    @Override
    protected void onStop() {
        super.onStop();
        if (relevando) finish();
    }

    private void deslizar(View boton) {
        boton.setOnTouchListener(
            new ArrastreLlamada(
                dp(RECORRIDO_DP),
                () -> {
                    if (invitacion != null) invitacion.cancel();
                    boton.setRotation(0f);
                },
                () -> {
                    if (Timbre.actual() == null || contestando) return;
                    detalle.setText("Desliza el botón hacia arriba");
                    if (conAnimaciones()) invitar();
                }
            )
        );
    }

    private void rechazar(View boton) {
        boton.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
        Timbre.dejarDeEscuchar(this);
        if (Timbre.responder(this, callId, Timbre.RECHAZAR)) TimbreLlamadaPlugin.entregarRechazo();
        despedir("Llamada rechazada");
    }

    private void silenciar() {
        Timbre.silenciar(this);
        pintarSilenciar();
    }

    /** Los botones de volumen callan el timbre, como en una llamada normal. */
    @Override
    public boolean onKeyDown(int tecla, KeyEvent evento) {
        boolean volumen = tecla == KeyEvent.KEYCODE_VOLUME_DOWN || tecla == KeyEvent.KEYCODE_VOLUME_UP;
        if (volumen && Timbre.actual() != null && !Timbre.silenciada()) {
            silenciar();
            return true;
        }
        return super.onKeyDown(tecla, evento);
    }

    @Override
    public void alTerminar(String id, String motivo) {
        if (!id.equals(callId)) return;
        if ("accepted".equals(motivo)) despedir("Contestada en otro dispositivo");
        else if ("rejected".equals(motivo) || Timbre.RECHAZAR.equals(motivo)) despedir("Llamada rechazada");
        else despedir("Llamada perdida");
    }

    /** Dice cómo terminó y se cierra sola. */
    private void despedir(String texto) {
        ondas.parar();
        if (invitacion != null) invitacion.cancel();
        mostrarControles(false);
        etiqueta.setText(texto);
        detalle.setText("");
        principal.postDelayed(this::finish, DESPEDIDA_MS);
    }

    // ---------- Presentación ----------

    private void mostrarControles(boolean visibles) {
        botones.setVisibility(visibles ? View.VISIBLE : View.INVISIBLE);
        silenciar.setVisibility(visibles ? View.VISIBLE : View.INVISIBLE);
    }

    private void pintarSilenciar() {
        boolean callada = Timbre.silenciada();
        silenciar.setText(callada ? "Silenciada" : "Silenciar");
        silenciar.setEnabled(!callada);
        silenciar.setAlpha(callada ? 0.6f : 1f);
        Drawable icono = ContextCompat.getDrawable(this, R.drawable.ic_silenciar);
        int lado = dp(20);
        icono.setBounds(0, 0, lado, lado);
        silenciar.setCompoundDrawablesRelative(icono, null, null, null);
    }

    private void respetarBordes(View contenido) {
        int margen = dp(20);
        ViewCompat.setOnApplyWindowInsetsListener(contenido, (v, insets) -> {
            Insets bordes = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
            v.setPadding(margen + bordes.left, margen + bordes.top, margen + bordes.right, margen + bordes.bottom);
            return insets;
        });
    }

    /** Mismas medidas que el decorado de la llamada dentro de la app (session-overlay.component.ts). */
    private void colocarInfinitos(int ancho, int alto) {
        int w = Math.round(ancho * 2.3f);
        int h = Math.round(w * 800f / 1400f);
        View principalInfinito = findViewById(R.id.infinito);
        View suave = findViewById(R.id.infinito_suave);
        FrameLayout.LayoutParams arriba = new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.LEFT);
        arriba.leftMargin = Math.round(ancho * 0.06f);
        arriba.topMargin = Math.round(alto * -0.17f);
        principalInfinito.setLayoutParams(arriba);
        principalInfinito.setRotation(-10f);
        FrameLayout.LayoutParams abajo = new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.LEFT);
        abajo.leftMargin = Math.round(ancho * 0.82f) - w;
        abajo.topMargin = Math.round(alto * 0.94f) - h;
        suave.setLayoutParams(abajo);
        suave.setRotation(14f);
        if (conAnimaciones()) {
            flotar(principalInfinito, 14, 9000);
            flotar(suave, -12, 11000);
        }
    }

    private void flotar(View vista, int recorrido, long duracion) {
        if (vista.getTag() != null) return;
        ObjectAnimator vaiven = ObjectAnimator.ofFloat(vista, View.TRANSLATION_Y, -dp(recorrido), dp(recorrido));
        vaiven.setDuration(duracion);
        vaiven.setRepeatCount(ValueAnimator.INFINITE);
        vaiven.setRepeatMode(ValueAnimator.REVERSE);
        vaiven.start();
        vista.setTag(vaiven);
    }

    private void entrar() {
        if (isFinishing() || !conAnimaciones()) return;
        View contenido = findViewById(R.id.contenido);
        contenido.setAlpha(0f);
        contenido.setTranslationY(dp(24));
        contenido.animate().alpha(1f).translationY(0f).setDuration(420).setInterpolator(new DecelerateInterpolator(2f)).start();
    }

    /** El botón de aceptar da un saltito cada pocos segundos: se ve dónde tocar sin leer. */
    private void invitar() {
        if (invitacion != null) invitacion.cancel();
        invitacion = ObjectAnimator.ofPropertyValuesHolder(
            findViewById(R.id.aceptar),
            PropertyValuesHolder.ofFloat(View.TRANSLATION_Y, 0f, -dp(12), 0f, -dp(5), 0f, 0f, 0f, 0f),
            PropertyValuesHolder.ofFloat(View.ROTATION, 0f, -8f, 8f, -4f, 0f, 0f, 0f, 0f)
        );
        invitacion.setDuration(2400);
        invitacion.setStartDelay(700);
        invitacion.setRepeatCount(ValueAnimator.INFINITE);
        invitacion.setInterpolator(new PathInterpolator(0.3f, 0f, 0.4f, 1f));
        invitacion.start();
    }

    private boolean conAnimaciones() {
        return Settings.Global.getFloat(getContentResolver(), Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f;
    }

    private int dp(int valor) {
        return Math.round(valor * getResources().getDisplayMetrics().density);
    }

    @Override
    protected void onDestroy() {
        Timbre.dejarDeEscuchar(this);
        principal.removeCallbacksAndMessages(null);
        for (int id : new int[] { R.id.infinito, R.id.infinito_suave }) {
            Object vaiven = findViewById(id).getTag();
            if (vaiven instanceof ObjectAnimator) ((ObjectAnimator) vaiven).cancel();
        }
        if (invitacion != null) invitacion.cancel();
        super.onDestroy();
    }
}
