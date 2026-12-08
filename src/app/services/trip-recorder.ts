import { Capacitor, PluginListenerHandle, registerPlugin } from '@capacitor/core';
import { GpsPoint } from '../models/interfaces';

/** Posición grabada por el servicio; `id` crece y sirve de cursor. */
export type RecordedFix = GpsPoint & { id: number };

export interface RecorderStatus {
  viaje: string;
  activo: boolean;
  /** Hora (ms) en que el viaje terminó solo; 0 si no. */
  termino: number;
  /** El ahorro de batería de Android no limita la app. */
  sinRestricciones?: boolean;
}

interface RecorridoEnCursoPlugin {
  empezar(options: { viaje: string; minutosParada: number }): Promise<void>;
  detener(): Promise<void>;
  estado(): Promise<RecorderStatus>;
  puntos(options: { viaje: string; desde: number; limite: number }): Promise<{ puntos: RecordedFix[] }>;
  borrar(options: { viaje: string }): Promise<void>;
  abrirAjustesBateria(): Promise<void>;
  addListener(event: 'cambio', listener: () => void): Promise<PluginListenerHandle>;
}
const plugin = registerPlugin<RecorridoEnCursoPlugin>('RecorridoEnCurso');
const PAGE = 1000;

/**
 * Servicio de Android que graba la ruta con la pantalla apagada o la app cerrada. Solo existe en Android:
 * en el navegador la ruta la sigue Geolocation.
 */
export const tripRecorder = {
  available: (): boolean =>
    Capacitor.getPlatform() === 'android' && Capacitor.isPluginAvailable('RecorridoEnCurso'),
  start: (tripId: string, autoStopMinutes: number): Promise<void> =>
    plugin.empezar({ viaje: tripId, minutosParada: autoStopMinutes }),
  stop: (): Promise<void> => plugin.detener(),
  status: (): Promise<RecorderStatus> => plugin.estado(),
  /** Todo lo grabado después del cursor. */
  async fixes(tripId: string, after: number): Promise<RecordedFix[]> {
    const all: RecordedFix[] = [];
    let cursor = after;
    for (;;) {
      const { puntos } = await plugin.puntos({ viaje: tripId, desde: cursor, limite: PAGE });
      all.push(...puntos);
      if (puntos.length < PAGE) return all;
      cursor = puntos[puntos.length - 1].id;
    }
  },
  clear: (tripId: string): Promise<void> => plugin.borrar({ viaje: tripId }),
  openBatterySettings: (): Promise<void> => plugin.abrirAjustesBateria(),
  onChange(listener: () => void): void {
    void plugin.addListener('cambio', listener);
  },
};
