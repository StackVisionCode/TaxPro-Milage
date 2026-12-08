package com.taxoffix.mileage;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.util.HashMap;
import java.util.Map;
import org.junit.Test;

public class LlamadaEntranteTest {

    private static final String OFICINA = "6f9619ff-8b86-d011-b42d-00c04fc964ff";
    private static final String CLIENTE = "7c9e6679-7425-40de-944b-e07fc1f90ae7";
    private static final long INICIO = LlamadaEntrante.fecha("2026-12-08T04:00:00.500Z");

    private static Map<String, String> datos() {
        Map<String, String> datos = new HashMap<>();
        datos.put("type", "call.incoming");
        datos.put("callId", "0f8fad5b-d9cb-469f-a165-70867728950e");
        datos.put("kind", "Video");
        datos.put("ringingAtUtc", "2026-12-08T04:00:00.500Z");
        datos.put("ringExpiresAtUtc", "2026-12-08T04:00:45.500Z");
        datos.put("tenantId", OFICINA);
        datos.put("recipientUserId", CLIENTE);
        return datos;
    }

    private static LlamadaEntrante leer(Map<String, String> datos, long ahora) {
        return LlamadaEntrante.desde(datos, OFICINA, CLIENTE, ahora, INICIO + 1000);
    }

    @Test
    public void suenaHastaQueVenceElTimbre() {
        LlamadaEntrante llamada = leer(datos(), INICIO + 5000);
        assertNotNull(llamada);
        assertTrue(llamada.video);
        assertEquals(40000, llamada.restanteMs);
    }

    @Test
    public void noSuenaSiYaVencio() {
        assertNull(leer(datos(), INICIO + 46000));
    }

    @Test
    public void conElRelojDelTelefonoMalPuestoSuenaIgual() {
        assertEquals(44000, leer(datos(), INICIO + 3_600_000L).restanteMs);
        assertEquals(44000, leer(datos(), INICIO - 3_600_000L).restanteMs);
    }

    @Test
    public void ignoraLaLlamadaDeOtraCuentaOSinSesion() {
        assertNull(LlamadaEntrante.desde(datos(), OFICINA, OFICINA, INICIO, INICIO));
        assertNull(LlamadaEntrante.desde(datos(), null, null, INICIO, INICIO));
    }

    @Test
    public void comparaLaCuentaSinImportarMayusculas() {
        assertNotNull(LlamadaEntrante.desde(datos(), OFICINA.toUpperCase(), CLIENTE.toUpperCase(), INICIO, INICIO));
    }

    @Test
    public void ignoraDatosRotos() {
        Map<String, String> sinId = datos();
        sinId.put("callId", "../otra");
        assertNull(leer(sinId, INICIO));
        Map<String, String> sinFecha = datos();
        sinFecha.remove("ringExpiresAtUtc");
        assertNull(leer(sinFecha, INICIO));
    }

    @Test
    public void nuncaSuenaMasDelTope() {
        Map<String, String> larga = datos();
        larga.put("ringExpiresAtUtc", "2026-12-08T06:00:00.000Z");
        assertEquals(LlamadaEntrante.TOPE_MS, leer(larga, INICIO).restanteMs);
    }
}
