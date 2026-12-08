package com.taxoffix.mileage;

import android.view.MotionEvent;
import android.view.View;
import android.view.animation.OvershootInterpolator;

/**
 * Botón que se desliza hacia arriba para actuar, así un roce en el bolsillo no contesta ni rechaza. El lector de
 * pantalla y el teclado no tocan la pantalla: usan el clic normal del botón.
 */
final class ArrastreLlamada implements View.OnTouchListener {

    private final float recorrido;
    private final Runnable alEmpezar;
    private final Runnable alSoltar;
    private float inicioY;
    private boolean arrastrando;

    /** `alSoltar`: se dejó a medias o fue solo un toque. */
    ArrastreLlamada(float recorrido, Runnable alEmpezar, Runnable alSoltar) {
        this.recorrido = recorrido;
        this.alEmpezar = alEmpezar;
        this.alSoltar = alSoltar;
    }

    @Override
    public boolean onTouch(View boton, MotionEvent evento) {
        switch (evento.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                arrastrando = true;
                inicioY = evento.getRawY();
                boton.animate().cancel();
                alEmpezar.run();
                break;
            case MotionEvent.ACTION_MOVE:
                if (!arrastrando) break;
                float subida = Math.max(0f, Math.min(inicioY - evento.getRawY(), recorrido));
                boton.setTranslationY(-subida);
                if (subida >= recorrido) {
                    arrastrando = false;
                    boton.performClick();
                }
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                if (!arrastrando) break;
                arrastrando = false;
                boton.animate().translationY(0f).setDuration(260).setInterpolator(new OvershootInterpolator()).withEndAction(alSoltar).start();
                break;
            default:
                break;
        }
        return true;
    }
}
