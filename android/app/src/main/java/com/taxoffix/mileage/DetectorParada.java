package com.taxoffix.mileage;

/**
 * Decide cuándo un recorrido terminó solo: el vehículo no se mueve o el GPS lleva mucho sin señal.
 * Los tiempos son del reloj monótono del teléfono, en milisegundos.
 */
final class DetectorParada {

    static final float PRECISION_UTIL_M = 50f;
    static final float VELOCIDAD_CONDUCIENDO_MS = 2.2f;
    static final double DESPLAZAMIENTO_M = 30;
    /** Un túnel o un estacionamiento no cierran el viaje; media hora sin señal, sí. */
    static final long SIN_SENAL_MS = 30 * 60_000L;
    private static final double RADIO_TIERRA_M = 6_371_000;

    private final long limiteMs;
    private boolean hayAncla;
    private double latitud;
    private double longitud;
    private long ultimoMovimiento;
    private long ultimaSenal;

    /** @param minutos minutos detenido antes de cerrar; 0 = solo manual. */
    DetectorParada(int minutos, long ahora) {
        limiteMs = minutos * 60_000L;
        ultimoMovimiento = ahora;
        ultimaSenal = ahora;
    }

    void registrar(long cuando, double lat, double lon, float precision, float velocidad) {
        if (precision > PRECISION_UTIL_M) return;
        ultimaSenal = Math.max(ultimaSenal, cuando);
        boolean seMueve =
            !hayAncla || velocidad >= VELOCIDAD_CONDUCIENDO_MS || metros(latitud, longitud, lat, lon) > Math.max(DESPLAZAMIENTO_M, precision);
        if (!seMueve) return;
        hayAncla = true;
        latitud = lat;
        longitud = lon;
        ultimoMovimiento = Math.max(ultimoMovimiento, cuando);
    }

    boolean termino(long ahora) {
        if (limiteMs == 0) return false;
        return ultimaSenal - ultimoMovimiento >= limiteMs || ahora - ultimaSenal >= Math.max(limiteMs, SIN_SENAL_MS);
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
