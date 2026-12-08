package com.taxoffix.mileage;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Botón "Rechazar" del aviso de llamada. */
public class RechazarLlamadaReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context context, Intent intent) {
        String callId = intent.getStringExtra(LlamadaEntranteActivity.EXTRA_ID);
        if (callId != null && Timbre.responder(context, callId, Timbre.RECHAZAR)) TimbreLlamadaPlugin.entregarRechazo();
    }
}
