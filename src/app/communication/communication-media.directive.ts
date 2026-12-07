import { Directive, ElementRef, Input, OnDestroy, inject } from '@angular/core';

/** Imagen de 1×1 transparente: sin ella el WebView de Android pinta su icono de "play" mientras no hay cuadros. */
const EMPTY_POSTER = 'data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw==';

/**
 * Conecta un `MediaStream` a un `<video>`/`<audio>` y lo mantiene reproduciendo.
 *
 * - Marca el elemento con la clase `has-frames` solo cuando de verdad hay imagen (la otra persona
 *   puede tener la cámara apagada o el video aún no llegó); la vista usa eso para mostrar un avatar.
 * - Reintenta `play()` cuando llegan los metadatos, cuando una pista vuelve a enviar y en el primer
 *   toque de la pantalla, por si el navegador bloqueó la reproducción automática.
 */
@Directive({ selector: 'video[appMedia],audio[appMedia]', standalone: true })
export class CommunicationMediaDirective implements OnDestroy {
  private element = inject<ElementRef<HTMLMediaElement>>(ElementRef);
  private stream: MediaStream | null = null;
  private detach: (() => void)[] = [];

  constructor() {
    const el = this.element.nativeElement;
    if (el instanceof HTMLVideoElement && !el.poster) el.poster = EMPTY_POSTER;
    const refresh = () => this.refreshFrames();
    for (const name of ['loadeddata', 'canplay', 'playing', 'timeupdate', 'resize', 'emptied', 'pause']) {
      el.addEventListener(name, refresh);
      this.detach.push(() => el.removeEventListener(name, refresh));
    }
    const play = () => this.play();
    el.addEventListener('loadedmetadata', play);
    document.addEventListener('pointerdown', play, { passive: true });
    this.detach.push(
      () => el.removeEventListener('loadedmetadata', play),
      () => document.removeEventListener('pointerdown', play)
    );
  }

  @Input() set appMedia(stream: MediaStream | null) {
    const el = this.element.nativeElement;
    if (el.srcObject !== stream) el.srcObject = stream;
    if (this.stream !== stream) {
      this.unwatchTracks();
      this.stream = stream;
      this.watchTracks();
    }
    this.play();
    this.refreshFrames();
  }

  ngOnDestroy() {
    this.unwatchTracks();
    this.detach.forEach((off) => off());
  }

  private trackOff: (() => void)[] = [];
  private watchTracks() {
    const stream = this.stream;
    if (!stream) return;
    const onChange = () => {
      this.play();
      this.refreshFrames();
    };
    const bind = (track: MediaStreamTrack) => {
      for (const name of ['unmute', 'mute', 'ended']) {
        track.addEventListener(name, onChange);
        this.trackOff.push(() => track.removeEventListener(name, onChange));
      }
    };
    stream.getTracks().forEach(bind);
    const added = (e: MediaStreamTrackEvent) => {
      bind(e.track);
      onChange();
    };
    stream.addEventListener('addtrack', added);
    stream.addEventListener('removetrack', onChange);
    this.trackOff.push(
      () => stream.removeEventListener('addtrack', added),
      () => stream.removeEventListener('removetrack', onChange)
    );
  }
  private unwatchTracks() {
    this.trackOff.forEach((off) => off());
    this.trackOff = [];
  }

  private play() {
    const el = this.element.nativeElement;
    if (el.srcObject && el.paused) void el.play().catch(() => undefined);
  }

  private refreshFrames() {
    const el = this.element.nativeElement;
    if (!(el instanceof HTMLVideoElement)) return;
    const live = (this.stream?.getVideoTracks() ?? []).some((t) => t.readyState === 'live' && !t.muted);
    el.classList.toggle('has-frames', live && el.videoWidth > 0 && el.readyState >= 2);
  }
}
