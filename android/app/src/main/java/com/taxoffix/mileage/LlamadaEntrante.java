package com.taxoffix.mileage;

import java.text.ParseException;
import java.text.SimpleDateFormat;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;
import java.util.regex.Pattern;

/** Llamada que está sonando. Solo lleva ids: el nombre de quien llama lo pide la app con su sesión. */
final class LlamadaEntrante {

    /** Ningún timbre dura más que esto. */
    static final long TOPE_MS = 3 * 60 * 1000L;
    /** Más diferencia que esta no es un aviso tarde: es el reloj del teléfono mal puesto. */
    private static final long RELOJ_MAL_MS = 5 * 60 * 1000L;
    private static final Pattern ID = Pattern.compile("[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}");

    final String id;
    final boolean video;
    final long restanteMs;

    LlamadaEntrante(String id, boolean video, long restanteMs) {
        this.id = id.toLowerCase(Locale.ROOT);
        this.video = video;
        this.restanteMs = Math.min(restanteMs, TOPE_MS);
    }

    /** Null si no es para la cuenta abierta, ya venció o viene incompleta. */
    static LlamadaEntrante desde(Map<String, String> datos, String oficina, String usuario, long ahora, long enviado) {
        if (!esDeLaCuenta(datos, oficina, usuario) || !esId(datos.get("callId"))) return null;
        long inicio = fecha(datos.get("ringingAtUtc"));
        long vence = fecha(datos.get("ringExpiresAtUtc"));
        if (inicio <= 0 || vence <= inicio) return null;
        boolean relojMal = ahora > vence + RELOJ_MAL_MS || ahora < inicio - RELOJ_MAL_MS;
        // Google no entrega el aviso después de vencido, así que su hora de envío sirve de referencia
        long restante = Math.min(vence - (relojMal && enviado > 0 ? enviado : ahora), vence - inicio);
        return restante <= 0 ? null : new LlamadaEntrante(datos.get("callId"), "Video".equals(datos.get("kind")), restante);
    }

    static boolean esDeLaCuenta(Map<String, String> datos, String oficina, String usuario) {
        return (
            oficina != null &&
            usuario != null &&
            oficina.equalsIgnoreCase(datos.get("tenantId")) &&
            usuario.equalsIgnoreCase(datos.get("recipientUserId"))
        );
    }

    static boolean esId(String valor) {
        return valor != null && ID.matcher(valor).matches();
    }

    /** Fecha UTC del servidor en milisegundos; 0 si no se entiende. `java.time` no existe en Android 7. */
    static long fecha(String iso) {
        if (iso == null) return 0;
        SimpleDateFormat formato = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT);
        formato.setTimeZone(TimeZone.getTimeZone("UTC"));
        formato.setLenient(false);
        try {
            return formato.parse(iso).getTime();
        } catch (ParseException e) {
            return 0;
        }
    }
}
