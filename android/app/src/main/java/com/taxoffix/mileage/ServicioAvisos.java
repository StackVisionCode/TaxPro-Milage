package com.taxoffix.mileage;

import androidx.annotation.NonNull;
import com.capacitorjs.plugins.pushnotifications.MessagingService;
import com.google.firebase.messaging.RemoteMessage;
import java.util.Map;

/** Recibe los push. Las llamadas suenan aquí, aunque la app esté cerrada; lo demás sigue por Capacitor. */
public class ServicioAvisos extends MessagingService {

    @Override
    public void onMessageReceived(@NonNull RemoteMessage mensaje) {
        Map<String, String> datos = mensaje.getData();
        String tipo = datos.get("type");
        if ("call.incoming".equals(tipo)) {
            LlamadaEntrante llamada = LlamadaEntrante.desde(
                datos,
                Timbre.oficina(this),
                Timbre.usuario(this),
                System.currentTimeMillis(),
                mensaje.getSentTime()
            );
            if (llamada != null) Timbre.sonar(this, llamada);
        } else if ("call.stopped".equals(tipo)) {
            String callId = datos.get("callId");
            if (!LlamadaEntrante.esId(callId) || !LlamadaEntrante.esDeLaCuenta(datos, Timbre.oficina(this), Timbre.usuario(this))) return;
            boolean sonaba = Timbre.actual() != null && Timbre.actual().id.equalsIgnoreCase(callId);
            Timbre.parar(this, callId, String.valueOf(datos.get("reason")));
            if (sonaba) TimbreLlamadaPlugin.avisarFin(callId);
        } else {
            super.onMessageReceived(mensaje);
        }
    }
}
