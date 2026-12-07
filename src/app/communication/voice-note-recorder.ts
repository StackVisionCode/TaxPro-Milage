import { signal } from '@angular/core';

export interface RecordedVoiceNote {
  blob: Blob;
  /** Tipo sin `;codecs=…`: es el que se declara al subir. */
  mimeType: string;
  durationMs: number;
  /** Hasta 48 picos de 0 a 100, para dibujar la onda. */
  waveform: number[];
}

const BARS = 48;
export const VOICE_NOTE_MIN_MS = 1000;
export const VOICE_NOTE_MAX_MS = 300000;

/**
 * Grabadora de notas de voz con `MediaRecorder` (igual que el portal web y que `GrabadoraNotaDeVoz` del
 * iPhone): mínimo 1 s, máximo 5 min, y una onda de picos medida mientras se graba.
 */
export class VoiceNoteRecorder {
  readonly recording = signal(false);
  readonly elapsedMs = signal(0);
  /** Nivel de voz en vivo, de 0 a 1. */
  readonly level = signal(0);
  /** Se llama al llegar al máximo: quien graba decide (lo normal es enviar). */
  onLimit?: () => void;
  private recorder: MediaRecorder | null = null;
  private stream: MediaStream | null = null;
  private chunks: Blob[] = [];
  private mimeType = 'audio/webm';
  private context: AudioContext | null = null;
  private analyser: AnalyserNode | null = null;
  private timer?: ReturnType<typeof setInterval>;
  private peaks: number[] = [];
  private startedAt = 0;

  get supported(): boolean {
    return (
      typeof navigator !== 'undefined' && !!navigator.mediaDevices?.getUserMedia && typeof MediaRecorder !== 'undefined'
    );
  }
  /** Empieza a grabar. Lanza un error con el texto a mostrar si no hay permiso o no arranca. */
  async start(): Promise<void> {
    if (this.recording()) return;
    if (!this.supported) throw new Error('Este dispositivo no permite grabar notas de voz.');
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
      });
    } catch (e) {
      const name = (e as { name?: string })?.name;
      throw new Error(
        name === 'NotAllowedError' || name === 'SecurityError'
          ? 'Activa el micrófono en los ajustes del teléfono para grabar una nota de voz.'
          : 'No se pudo empezar a grabar. Inténtalo de nuevo.'
      );
    }
    try {
      const preferred = this.pickMimeType();
      try {
        this.recorder = new MediaRecorder(this.stream, preferred ? { mimeType: preferred } : undefined);
      } catch {
        this.recorder = new MediaRecorder(this.stream);
      }
      this.mimeType = this.recorder.mimeType || preferred || 'audio/webm';
      this.chunks = [];
      this.peaks = [];
      this.recorder.ondataavailable = (event) => {
        if (event.data.size > 0) this.chunks.push(event.data);
      };
      this.recorder.start();
    } catch {
      this.release();
      throw new Error('No se pudo empezar a grabar. Inténtalo de nuevo.');
    }
    this.meter(this.stream);
    this.startedAt = Date.now();
    this.elapsedMs.set(0);
    this.level.set(0);
    this.recording.set(true);
    this.timer = setInterval(() => {
      const elapsed = Date.now() - this.startedAt;
      this.elapsedMs.set(elapsed);
      const level = this.sample();
      this.level.set(level);
      this.peaks.push(Math.round(level * 100));
      if (elapsed >= VOICE_NOTE_MAX_MS) this.onLimit?.();
    }, 100);
  }
  /** Termina y devuelve la nota, o null si duró menos de un segundo. Siempre suelta el micrófono. */
  async stop(): Promise<RecordedVoiceNote | null> {
    const recorder = this.recorder;
    if (!recorder) {
      this.release();
      return null;
    }
    const durationMs = Math.min(VOICE_NOTE_MAX_MS, Date.now() - this.startedAt);
    const mimeType = this.mimeType.split(';')[0] || 'audio/webm';
    const blob = await new Promise<Blob>((resolve) => {
      if (recorder.state === 'inactive') {
        resolve(new Blob(this.chunks, { type: mimeType }));
        return;
      }
      recorder.onstop = () => resolve(new Blob(this.chunks, { type: mimeType }));
      recorder.stop();
    });
    const waveform = VoiceNoteRecorder.resample(this.peaks);
    this.release();
    if (durationMs < VOICE_NOTE_MIN_MS || !blob.size) return null;
    return { blob, mimeType, durationMs, waveform };
  }
  cancel() {
    try {
      if (this.recorder && this.recorder.state !== 'inactive') this.recorder.stop();
    } catch {
      /* ya estaba detenida */
    }
    this.release();
  }
  /** Reduce los picos medidos a 48 barras promediando por tramos. */
  static resample(peaks: number[]): number[] {
    if (peaks.length <= BARS) return [...peaks];
    const step = peaks.length / BARS;
    return Array.from({ length: BARS }, (_, i) => {
      const from = Math.floor(i * step);
      const to = Math.max(from + 1, Math.floor((i + 1) * step));
      const slice = peaks.slice(from, Math.min(to, peaks.length));
      return slice.length ? Math.round(slice.reduce((a, b) => a + b, 0) / slice.length) : 0;
    });
  }
  private pickMimeType(): string {
    const supports = (type: string) =>
      typeof MediaRecorder.isTypeSupported === 'function' && MediaRecorder.isTypeSupported(type);
    // El WebView de Android graba webm/opus; Safari solo mp4/AAC.
    for (const type of ['audio/webm;codecs=opus', 'audio/webm', 'audio/mp4']) if (supports(type)) return type;
    return '';
  }
  private meter(stream: MediaStream) {
    try {
      const Context: typeof AudioContext | undefined =
        window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!Context) return;
      this.context = new Context();
      this.analyser = this.context.createAnalyser();
      this.analyser.fftSize = 512;
      this.context.createMediaStreamSource(stream).connect(this.analyser);
    } catch {
      this.analyser = null;
    }
  }
  /** Pico de amplitud del último tramo, de 0 a 1. */
  private sample(): number {
    if (!this.analyser) return 0;
    const data = new Uint8Array(this.analyser.fftSize);
    this.analyser.getByteTimeDomainData(data);
    let peak = 0;
    for (const value of data) peak = Math.max(peak, Math.abs(value - 128) / 128);
    return Math.min(1, peak);
  }
  private release() {
    clearInterval(this.timer);
    this.timer = undefined;
    this.stream?.getTracks().forEach((track) => track.stop());
    this.stream = null;
    this.recorder = null;
    this.analyser = null;
    void this.context?.close().catch(() => undefined);
    this.context = null;
    this.chunks = [];
    this.recording.set(false);
    this.level.set(0);
  }
}
