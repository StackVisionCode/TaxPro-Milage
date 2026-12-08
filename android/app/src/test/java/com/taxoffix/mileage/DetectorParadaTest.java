package com.taxoffix.mileage;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class DetectorParadaTest {

    private static final long MINUTO = 60_000;

    @Test
    public void terminaTrasLosMinutosDetenidoYRecuerdaElUltimoMovimiento() {
        DetectorParada detector = new DetectorParada(5, 0);
        detector.registrar(MINUTO, 25.76, -80.19, 5, 15);
        for (int m = 2; m <= 5; m++) detector.registrar(m * MINUTO, 25.76, -80.19, 5, 0);
        assertFalse(detector.termino(5 * MINUTO));
        detector.registrar(6 * MINUTO, 25.76, -80.19, 5, 0);
        assertTrue(detector.termino(6 * MINUTO));
        assertEquals(MINUTO, detector.ultimoMovimiento());
    }

    @Test
    public void elTraficoLentoCuentaComoMovimiento() {
        DetectorParada detector = new DetectorParada(5, 0);
        // 40 m por minuto: menos de 2 mph
        for (int m = 1; m <= 20; m++) detector.registrar(m * MINUTO, 25.76 + m * 0.00036, -80.19, 8, 0.6f);
        assertFalse(detector.termino(20 * MINUTO));
    }

    @Test
    public void elRuidoDelGpsNoCuentaComoMovimiento() {
        DetectorParada detector = new DetectorParada(5, 0);
        for (int m = 0; m <= 6; m++) detector.registrar(m * MINUTO, 25.76 + (m % 2) * 0.0003, -80.19, 45, 0.3f);
        assertTrue(detector.termino(6 * MINUTO));
    }

    @Test
    public void unTunelNoTerminaElViajePeroMediaHoraSinSenalSi() {
        DetectorParada detector = new DetectorParada(5, 0);
        detector.registrar(MINUTO, 25.76, -80.19, 5, 20);
        assertFalse(detector.termino(20 * MINUTO));
        assertTrue(detector.termino(31 * MINUTO));
    }

    @Test
    public void enModoManualNuncaTerminaSolo() {
        assertFalse(new DetectorParada(0, 0).termino(10 * 60 * MINUTO));
    }
}
