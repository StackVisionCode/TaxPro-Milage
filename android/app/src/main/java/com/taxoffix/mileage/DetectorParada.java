package com.taxoffix.mileage;

/**
 * Decide cuándo un recorrido terminó solo: el vehículo no se mueve o el GPS lleva mucho sin señal.
 * Al cumplirse los minutos elegidos no lo cierra: espera hasta media hora por si era un tapón o una parada corta.
 * Los tiempos son del reloj monótono del teléfono, en milisegundos.
 */
final class DetectorParada {

    static final float PRECISION_UTIL_M = 50f;
    static final float VELOCIDAD_CONDUCIENDO_MS = 2.2f;
    static final double DESPLAZAMIENTO_M = 30;
    /** Desde que se detuvo, lo que puede seguir abierto el viaje por si vuelve a arrancar. */
    static final long ESPERA_MS = 30 * 60_000L;
    /** En espera, caminar no reabre el viaje: hace falta velocidad de vehículo o alejarse de verdad. */
    static final float VELOCIDAD_REANUDAR_MS = 4.2f;
    static final double ALEJARSE_M = 300;
    /** Un túnel, un estacionamiento o el ahorro de batería no cierran el viaje; dos horas sin señal, sí. */
    static final long SIN_SENAL_MS = 120 * 60_000L;
    private static final double RADIO_TIERRA_M = 6_371_000;

    private final long limiteMs;
    private boolean hayAncla;
    private double latitud;
    private double longitud;
    private long ultimoMovimiento;
    private long ultimaSenal;
    private int rapidas;

    /** @param minutos minutos detenido antes de cerrar; 0 = solo manual. */
    DetectorParada(int minutos, long ahora) {
        limiteMs = minutos * 60_000L;
        ultimoMovimiento = ahora;
        ultimaSenal = ahora;
    }

    void registrar(long cuando, double lat, double lon, float precision, float velocidad) {
        if (precision > PRECISION_UTIL_M) return;
        boolean esperaba = enEspera();
        ultimaSenal = Math.max(ultimaSenal, cuando);
        // Dos seguidas: una sola puede ser un salto del GPS
        rapidas = velocidad >= VELOCIDAD_REANUDAR_MS ? rapidas + 1 : 0;
        double metros = hayAncla ? metros(latitud, longitud, lat, lon) : 0;
        boolean seMueve = esperaba
            ? rapidas >= 2 || metros > ALEJARSE_M
            : !hayAncla || velocidad >= VELOCIDAD_CONDUCIENDO_MS || metros > Math.max(DESPLAZAMIENTO_M, precision);
        if (!seMueve) return;
        hayAncla = true;
        latitud = lat;
        longitud = lon;
        ultimoMovimiento = Math.max(ultimoMovimiento, cuando);
    }

    /** Detenido los minutos elegidos: el viaje sigue abierto por si vuelve a arrancar. */
    boolean enEspera() {
        return limiteMs > 0 && ultimaSenal - ultimoMovimiento >= limiteMs;
    }

    boolean termino(long ahora) {
        if (limiteMs == 0) return false;
        // Ya detenido, cuenta el reloj: dentro de un edificio puede no llegar otra señal
        long detenido = (enEspera() ? ahora : ultimaSenal) - ultimoMovimiento;
        return detenido >= Math.max(limiteMs, ESPERA_MS) || ahora - ultimaSenal >= Math.max(limiteMs, SIN_SENAL_MS);
    }

    /** Última vez que el vehículo se movió: ahí acabó el viaje, no al vencer la espera. */
    long ultimoMovimiento() {
        return ultimoMovimiento;
    }

    static double metros(double lat1, double lon1, double lat2, double lon2) {
        double dLat = Math.toRadians(lat2 - lat1);
        double dLon = Math.toRadians(lon2 - lon1);
        double a =
            Math.pow(Math.sin(dLat / 2), 2) +
            Math.cos(Math.toRadians(lat1)) * Math.cos(Math.toRadians(lat2)) * Math.pow(Math.sin(dLon / 2), 2);
        return RADIO_TIERRA_M * 2 * Math.asin(Math.min(1, Math.sqrt(a)));
    }
}
