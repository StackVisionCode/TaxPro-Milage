package com.taxoffix.mileage;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.AttributeSet;
import android.view.View;
import android.view.animation.LinearInterpolator;
import androidx.annotation.Nullable;

/** Ondas que salen del avatar mientras suena. Con las animaciones del teléfono apagadas queda el aro fijo. */
public class OndasView extends View {

    private static final int AZUL = 0x1466FF;
    private static final int ONDAS = 3;
    /** Aro fijo de 152 dp, el mismo de la llamada dentro de la app. */
    private static final float ARO_DP = 76f;

    private final Paint pintura = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float aro = ARO_DP * getResources().getDisplayMetrics().density;
    private ValueAnimator animacion;
    private float avance;

    public OndasView(Context context, @Nullable AttributeSet attrs) {
        super(context, attrs);
    }

    void empezar() {
        if (animacion != null) return;
        animacion = ValueAnimator.ofFloat(0f, 1f);
        animacion.setDuration(3600);
        animacion.setRepeatCount(ValueAnimator.INFINITE);
        animacion.setInterpolator(new LinearInterpolator());
        animacion.addUpdateListener(a -> {
            avance = (float) a.getAnimatedValue();
            invalidate();
        });
        animacion.start();
    }

    void parar() {
        if (animacion != null) animacion.cancel();
        animacion = null;
        invalidate();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float x = getWidth() / 2f;
        float y = getHeight() / 2f;
        float maximo = Math.min(x, y);
        if (animacion != null) for (int i = 0; i < ONDAS; i++) {
            float fase = (avance + i / (float) ONDAS) % 1f;
            float abierto = 1f - (1f - fase) * (1f - fase);
            pintura.setColor(AZUL | ((int) (70 * (1f - fase)) << 24));
            canvas.drawCircle(x, y, aro + (maximo - aro) * abierto, pintura);
        }
        pintura.setColor(AZUL | (71 << 24));
        canvas.drawCircle(x, y, Math.min(aro, maximo), pintura);
    }

    @Override
    protected void onDetachedFromWindow() {
        parar();
        super.onDetachedFromWindow();
    }
}
