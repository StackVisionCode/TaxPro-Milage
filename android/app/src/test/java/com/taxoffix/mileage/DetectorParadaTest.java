package com.taxoffix.mileage;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class DetectorParadaTest {

    private static final long MINUTO = 60_000;

    @Test
    public void alCumplirLosMinutosEsperaYTerminaALaMediaHoraConLaHoraDeLlegada() {
        DetectorParada detector = new DetectorParada(5, 0);
        detector.registrar(MINUTO, 25.76, -80.19, 5, 15);
        for (int m = 2; m <= 5; m++) detector.registrar(m * MINUTO, 25.76, -80.19, 5, 0);
        assertFalse(detector.enEspera());
        for (int m = 6; m <= 30; m++) {
            detector.registrar(m * MINUTO, 25.76, -80.19, 5, 0);
            assertTrue(detector.enEspera());
            assertFalse(detector.termino(m * MINUTO));
        }
        detector.registrar(31 * MINUTO, 25.76, -80.19, 5, 0);
        assertTrue(detector.termino(31 * MINUTO));
        assertEquals(MINUTO, detector.ultimoMovimiento());
    }

    @Test
    public void unTaponLargoNoCortaElViaje() {
        DetectorParada detector = new DetectorParada(5, 0);
        detector.registrar(MINUTO, 25.76, -80.19, 5, 15);
        detector.registrar(13 * MINUTO, 25.76, -80.19, 5, 0);
        assertTrue(detector.enEspera());
        detector.registrar(13 * MINUTO + 3000, 25.7602, -80.19, 5, 9);
        detector.registrar(13 * MINUTO + 6000, 25.7605, -80.19, 5, 10);
        assertFalse(detector.enEspera());
        assertFalse(detector.termino(14 * MINUTO));
    }

    @Test
    public void elTaponQueAvanzaDespacioTambienSigue() {
        DetectorParada detector = new DetectorParada(5, 0);
        detector.registrar(7 * MINUTO, 25.76, -80.19, 5, 0);
        detector.registrar(13 * MINUTO, 25.76, -80.19, 5, 0);
        assertTrue(detector.enEspera());
        detector.registrar(15 * MINUTO, 25.7630, -80.19, 8, 1.5f);
        assertFalse(detector.enEspera());
    }

    @Test
    public void caminarOUnSaltoDelGpsNoReabrenElViaje() {
        DetectorParada detector = new DetectorParada(5, 0);
        detector.registrar(MINUTO, 25.76, -80.19, 5, 15);
        detector.registrar(7 * MINUTO, 25.76, -80.19, 5, 0);
        detector.registrar(8 * MINUTO, 25.7605, -80.19, 10, 1.2f);
        detector.registrar(9 * MINUTO, 25.7603, -80.19, 10, 6);
        detector.registrar(10 * MINUTO, 25.7603, -80.19, 10, 0);
        assertTrue(detector.enEspera());
        assertEquals(MINUTO, detector.ultimoMovimiento());
    }

    @Test
    public void unLimiteMayorQueLaEsperaSeRespeta() {
        DetectorParada detector = new DetectorParada(60, 0);
        detector.registrar(MINUTO, 25.76, -80.19, 5, 15);
        detector.registrar(45 * MINUTO, 25.76, -80.19, 5, 0);
        assertFalse(detector.enEspera() || detector.termino(45 * MINUTO));
        detector.registrar(61 * MINUTO, 25.76, -80.19, 5, 0);
        assertTrue(detector.termino(61 * MINUTO));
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
        for (int m = 0; m <= 30; m++) detector.registrar(m * MINUTO, 25.76 + (m % 2) * 0.0003, -80.19, 45, 0.3f);
        assertTrue(detector.termino(30 * MINUTO));
    }

    @Test
    public void unaHoraSinSenalNoTerminaElViajePeroDosSi() {
        DetectorParada detector = new DetectorParada(5, 0);
        detector.registrar(MINUTO, 25.76, -80.19, 5, 20);
        assertFalse(detector.termino(60 * MINUTO));
        assertTrue(detector.termino(121 * MINUTO));
    }

    @Test
    public void enModoManualNuncaTerminaSolo() {
        assertFalse(new DetectorParada(0, 0).termino(10 * 60 * MINUTO));
    }
}
