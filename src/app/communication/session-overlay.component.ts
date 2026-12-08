import { Component, OnDestroy, effect, inject, signal } from '@angular/core';
import { IonIcon, Platform } from '@ionic/angular';
import { Subscription } from 'rxjs';
import { addIcons } from 'ionicons';
import {
  call,
  videocam,
  micOutline,
  micOffOutline,
  videocamOutline,
  videocamOffOutline,
  logOutOutline,
  chevronDownOutline,
  expandOutline,
} from 'ionicons/icons';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { MobileSessionService, SESSION_CHANGED } from './mobile-session.service';
import { CommunicationMediaDirective } from './communication-media.directive';
import { isEmbedded } from './embedded-host';
import { incomingRing } from './incoming-ring';
@Component({
  selector: 'app-session-overlay',
  standalone: true,
  imports: [CommunicationMediaDirective, IonIcon, InfinityLoaderComponent],
  template: ` @if (calls.session(); as s) {
    <section
      class="call-overlay"
      [class.is-incoming]="s.phase === 'incoming'"
      [class.is-meeting]="s.type === 'meeting'"
      [class.is-call]="s.type === 'call'"
      [class.is-blue]="s.type === 'call' && s.phase !== 'incoming'"
      [class.is-mini]="isMini(s)"
      [style.transform]="isMini(s) ? 'translate(' + offset().x + 'px,' + offset().y + 'px)' : null"
      role="dialog"
      [attr.aria-modal]="isMini(s) ? null : 'true'"
      [attr.aria-label]="isMini(s) ? 'Llamada o reunión en ventana flotante' : 'Llamada o reunión'"
      (pointerdown)="dragStart($event, s)"
      (pointermove)="dragMove($event)"
      (pointerup)="dragEnd($event, s)"
      (pointercancel)="dragEnd($event, s)"
    >
      @if(canMinimize(s) && !isMini(s)){
      <button type="button" class="minimize" aria-label="Minimizar a ventana flotante" (click)="minimize()">
        <ion-icon name="chevron-down-outline" aria-hidden="true" />
      </button>
      }
      <!-- Ventana flotante: cara de la sesión cuando no hay video, y controles mínimos -->
      <div class="mini-face" aria-hidden="true">
        <span class="mini-face__avatar">{{ initials(s.title) }}</span>
        <span class="mini-face__title">{{ s.title }}</span>
        <span class="mini-face__status">{{ phase(s.phase) }}</span>
      </div>
      <div class="mini-bar">
        <button type="button" class="mini-bar__btn" aria-label="Volver a pantalla completa" (click)="expand()">
          <ion-icon name="expand-outline" aria-hidden="true" />
        </button>
        <button
          type="button"
          class="mini-bar__btn danger"
          [attr.aria-label]="s.type === 'meeting' ? 'Salir de la reunión' : 'Colgar'"
          (click)="run(calls.hangup())"
        >
          <ion-icon [class.off]="s.type !== 'meeting'" [name]="s.type === 'meeting' ? 'log-out-outline' : 'call'" aria-hidden="true" />
        </button>
      </div>
      <div class="deco" aria-hidden="true">
        <img class="deco__main" src="assets/3d/infinity-3d.png" alt="" aria-hidden="true" />
        <img class="deco__blur" src="assets/3d/infinity-3d.png" alt="" aria-hidden="true" />
      </div>
      <header>
        <span class="label">{{
          s.phase === 'incoming'
            ? s.kind === 'Video'
              ? 'Videollamada entrante'
              : phase(s.phase)
            : s.type === 'call'
            ? 'Llamada'
            : 'Reunión'
        }}</span>
        <div class="avatar" aria-hidden="true">
          <span>{{ initials(s.title) }}</span>
        </div>
        <h2>{{ s.title }}</h2>
        <p class="status" [class.sr-only]="s.phase === 'incoming'">
          @if(s.phase==='outgoing' || s.phase==='joining' || s.phase==='reconnecting'){
          <app-infinity-loader [size]="28" [light]="true" aria-hidden="true" />
          }@else if(s.phase==='active'){<i class="dot" aria-hidden="true"></i>}
          {{ phase(s.phase) }}
        </p>
      </header>
      @if(calls.error()){
      <p class="error" role="alert">{{ calls.error() }}</p>
      } @if(calls.recording()){
      <p class="recording"><i class="dot rec" aria-hidden="true"></i>Grabacion: {{ calls.recording() }}</p>
      }
      <div class="videos">
        @if(calls.videoEnabled() && calls.local(); as stream){
        <figure class="self">
          <video [appMedia]="stream" autoplay playsinline [muted]="true"></video>
          <figcaption>Tu {{ calls.videoEnabled() ? '' : '· camara apagada' }}</figcaption>
        </figure>
        } @for(peer of calls.remote();track peer.id+peer.source){
        @if(peer.source !== 'screen' || hasVideo(peer.stream)){
        <figure
          class="remote"
          [class.audio-only]="!hasVideo(peer.stream)"
          [class.screen]="peer.source === 'screen'"
        >
          <span class="figure__avatar" aria-hidden="true">{{ initials(peer.name) }}</span>
          <video [appMedia]="peer.stream" autoplay playsinline></video>
          <figcaption>
            {{ peer.name }} {{ peer.source === 'screen' ? '· pantalla' : '' }}
          </figcaption>
        </figure>
        } }
      </div>
      @if(s.phase==='waiting'){
      <div class="waiting">
        <app-infinity-loader [size]="64" [light]="true" aria-hidden="true" />
        <p>Espera a que la oficina te admita.</p>
      </div>
      } @if(calls.consent()){
      <div class="consent">
        <p>La oficina solicita grabar esta sesion. ¿Das tu consentimiento?</p>
        <button class="yes" (click)="run(calls.respondConsent(true))">Aceptar grabacion</button
        ><button (click)="run(calls.respondConsent(false))">No aceptar</button>
      </div>
      }
      <footer>
        @if(s.phase==='incoming' && calls.answering()){
        <div class="answering" role="status">
          <app-infinity-loader [size]="56" [light]="true" aria-hidden="true" />
          <p>Conectando…</p>
          <button type="button" class="answering__cancel" (click)="run(calls.hangup())">Cancelar</button>
        </div>
        }@else if(s.phase==='incoming'){
        <div class="ring">
          <button
            class="ring__btn hangup"
            aria-label="Rechazar"
            (click)="run(calls.hangup())"
          >
            <span class="ring__circle"><ion-icon class="off" name="call" aria-hidden="true" /></span>
            <span class="ring__label" aria-hidden="true">Rechazar</span>
          </button>
          <button
            class="ring__btn accept"
            [attr.aria-label]="s.kind === 'Video' ? 'Contestar con video' : 'Contestar'"
            (click)="run(calls.accept())"
          >
            <span class="ring__circle"
              ><ion-icon [name]="s.kind === 'Video' ? 'videocam' : 'call'" aria-hidden="true"
            /></span>
            <span class="ring__label" aria-hidden="true">Aceptar</span>
          </button>
        </div>
        }@else{
        <div class="panel">
          @if(s.phase==='active'){
          <div class="panel__row">
            <button
              class="ctl"
              [class.is-off]="!calls.audioEnabled()"
              [attr.aria-pressed]="!calls.audioEnabled()"
              [attr.aria-label]="calls.audioEnabled() ? 'Silenciar micrófono' : 'Activar micrófono'"
              (click)="calls.toggleAudio()"
            >
              <span class="ctl__circle"
                ><ion-icon
                  [name]="calls.audioEnabled() ? 'mic-outline' : 'mic-off-outline'"
                  aria-hidden="true"
              /></span>
              <span class="ctl__label">{{ calls.audioEnabled() ? 'Silenciar' : 'Activar' }}</span>
            </button>
            <button
              class="ctl"
              [class.is-off]="!calls.videoEnabled()"
              [attr.aria-label]="calls.videoEnabled() ? 'Apagar cámara' : 'Activar cámara'"
              (click)="run(calls.toggleVideo())"
            >
              <span class="ctl__circle"
                ><ion-icon
                  [name]="calls.videoEnabled() ? 'videocam-outline' : 'videocam-off-outline'"
                  aria-hidden="true"
              /></span>
              <span class="ctl__label">Cámara</span>
            </button>
            @if(s.type === 'meeting'){
            <button class="ctl ctl--end" aria-label="Salir de la reunión" (click)="run(calls.hangup())">
              <span class="ctl__circle"><ion-icon name="log-out-outline" aria-hidden="true" /></span>
              <span class="ctl__label">Salir</span>
            </button>
            }
          </div>
          } @if(s.type !== 'meeting' || s.phase !== 'active'){
          <button class="hangup end" (click)="run(calls.hangup())">
            <ion-icon
              [class.off]="s.type !== 'meeting'"
              [name]="s.type === 'meeting' ? 'log-out-outline' : 'call'"
              aria-hidden="true"
            />
            {{ s.type === 'meeting' ? 'Salir' : 'Colgar' }}
          </button>
          }
        </div>
        }
      </footer>
    </section>
    } @else if (calls.notice()) {
    <p class="call-notice" role="status">{{ calls.notice() }}</p>
    }`,
  styles: [
    `
      .call-overlay {
        position: fixed;
        inset: 0;
        z-index: 100000;
        overflow-x: hidden;
        overflow-y: auto;
        display: flex;
        flex-direction: column;
        gap: 14px;
        padding: calc(env(safe-area-inset-top, 0px) + 20px) 20px
          calc(env(safe-area-inset-bottom, 0px) + 20px);
        background: #111318;
        color: #fff;
        text-align: center;
        font-family: 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
      }
      .call-overlay.is-blue {
        background: linear-gradient(180deg, #12b8ff, #1466ff);
      }
      .call-overlay > * {
        position: relative;
        z-index: 1;
      }
      h2,
      p,
      figure {
        margin: 0;
      }
      button {
        font-family: inherit;
        color: #fff;
        cursor: pointer;
      }
      button:focus-visible {
        outline: 2px solid #fff;
        outline-offset: 3px;
      }
      .sr-only {
        position: absolute !important;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }

      /* ---------- Infinito 3D de fondo ---------- */
      .call-overlay > .deco {
        position: absolute;
        inset: 0;
        z-index: 0;
        overflow: hidden;
        pointer-events: none;
        display: none;
      }
      .is-incoming > .deco,
      .is-blue > .deco {
        display: block;
      }
      .deco img {
        position: absolute;
        width: 230%;
        max-width: none;
        height: auto;
        pointer-events: none;
        user-select: none;
      }
      .deco__main {
        top: -17%;
        left: 6%;
        opacity: 0.6;
        transform: rotate(-10deg);
      }
      .deco__blur {
        bottom: 6%;
        right: 18%;
        opacity: 0.22;
        filter: blur(14px);
        transform: rotate(14deg);
      }
      .is-blue .deco__main {
        opacity: 0.5;
      }
      .is-blue .deco__blur {
        opacity: 0.18;
      }
      /* Con video en pantalla el decorado estorba */
      .call-overlay:has(figure:not(.audio-only)) > .deco {
        display: none;
      }

      /* ---------- Identidad ---------- */
      header {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 10px;
        margin-top: clamp(16px, 11vh, 110px);
      }
      .label {
        font-size: 12px;
        font-weight: 600;
        letter-spacing: 1px;
        text-transform: uppercase;
        color: rgba(255, 255, 255, 0.6);
      }
      .is-blue .label {
        color: rgba(255, 255, 255, 0.8);
      }
      .avatar {
        display: grid;
        place-items: center;
        width: 152px;
        height: 152px;
        margin: 14px 0 10px;
        border-radius: 50%;
        background: rgba(20, 102, 255, 0.28);
      }
      .is-blue .avatar {
        background: rgba(255, 255, 255, 0.22);
      }
      .avatar span {
        display: grid;
        place-items: center;
        width: 112px;
        height: 112px;
        border-radius: 50%;
        background: #dcebff;
        color: #1466ff;
        font-size: 38px;
        font-weight: 700;
      }
      .is-blue .avatar span {
        background: #fff;
      }
      h2 {
        font-size: 32px;
        line-height: 1.15;
        font-weight: 600;
        letter-spacing: -0.5px;
        overflow-wrap: anywhere;
      }
      .status,
      .recording {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: 8px;
        align-self: center;
        min-height: 32px;
        padding: 4px 14px;
        border-radius: 16px;
        background: rgba(255, 255, 255, 0.16);
        font-size: 13px;
        font-weight: 600;
      }
      .dot {
        width: 8px;
        height: 8px;
        border-radius: 50%;
        background: #4ade80;
      }
      .dot.rec {
        background: #ff5a5a;
      }
      .error {
        align-self: center;
        padding: 10px 14px;
        border-radius: 16px;
        background: rgba(220, 38, 38, 0.22);
        color: #fecaca;
        font-size: 14px;
        line-height: 1.4;
      }
      .is-blue .error {
        background: rgba(11, 31, 77, 0.45);
        color: #fff;
      }

      /* Reunion, o llamada con video: cabecera compacta arriba a la izquierda */
      .is-meeting header,
      .call-overlay:has(figure:not(.audio-only)) header {
        align-items: flex-start;
        gap: 4px;
        margin-top: 0;
        text-align: left;
      }
      .is-meeting .avatar,
      .is-meeting .label,
      .call-overlay:has(figure:not(.audio-only)) .avatar,
      .call-overlay:has(figure:not(.audio-only)) .label {
        display: none;
      }
      .is-meeting h2,
      .call-overlay:has(figure:not(.audio-only)) h2 {
        font-size: 17px;
        line-height: 1.3;
        letter-spacing: 0;
      }
      .is-meeting .status,
      .call-overlay:has(figure:not(.audio-only)) .status {
        align-self: flex-start;
        min-height: 0;
        padding: 0;
        background: none;
        font-size: 12px;
        font-weight: 500;
        color: rgba(255, 255, 255, 0.7);
      }

      /* ---------- Video ---------- */
      .videos {
        position: relative;
        flex: 1 1 0;
        min-height: 0;
        display: flex;
        flex-direction: column;
        gap: 10px;
        overflow-y: auto;
      }
      figure {
        position: relative;
        flex: 1 1 0;
        min-height: 140px;
        overflow: hidden;
        border-radius: 24px;
        background: #1b1e26;
      }
      .is-blue figure {
        background: rgba(11, 31, 77, 0.4);
      }
      video {
        display: block;
        width: 100%;
        height: 100%;
        object-fit: cover;
      }
      .screen video {
        object-fit: contain;
      }
      figcaption {
        position: absolute;
        left: 12px;
        bottom: 12px;
        max-width: calc(100% - 24px);
        padding: 6px 12px;
        border-radius: 14px;
        background: rgba(0, 0, 0, 0.45);
        -webkit-backdrop-filter: blur(8px);
        backdrop-filter: blur(8px);
        font-size: 12px;
        font-weight: 600;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      /* Propia imagen en miniatura cuando hay video remoto */
      .videos:has(figure.remote:not(.audio-only)) figure.self {
        position: absolute;
        top: 12px;
        right: 12px;
        z-index: 2;
        flex: none;
        width: 104px;
        height: 148px;
        min-height: 0;
        border: 1.5px solid rgba(255, 255, 255, 0.85);
        border-radius: 20px;
        box-shadow: 0 8px 24px rgba(0, 0, 0, 0.35);
      }
      .videos:has(figure.remote:not(.audio-only)) figure.self figcaption {
        display: none;
      }
      /* Participante sin video: el elemento sigue vivo para reproducir el audio */
      figure.audio-only {
        flex: 0 0 auto;
        align-self: flex-start;
        min-height: 0;
        padding: 0;
        border-radius: 18px;
        background: rgba(255, 255, 255, 0.12);
      }
      .audio-only video {
        height: 0;
      }
      .audio-only figcaption {
        position: static;
        max-width: none;
        padding: 9px 14px;
        background: none;
        -webkit-backdrop-filter: none;
        backdrop-filter: none;
      }
      .is-call figure.audio-only {
        position: absolute;
        width: 1px;
        height: 1px;
        opacity: 0;
        pointer-events: none;
      }

      /* ---------- Sala de espera y consentimiento ---------- */
      .waiting {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 12px;
        padding: 8px 0;
        font-size: 15px;
        color: rgba(255, 255, 255, 0.8);
      }
      .consent {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
        padding: 16px;
        border-radius: 24px;
        background: rgba(42, 45, 53, 0.85);
        -webkit-backdrop-filter: blur(20px);
        backdrop-filter: blur(20px);
      }
      .is-blue .consent {
        background: rgba(11, 31, 77, 0.4);
      }
      .consent p {
        width: 100%;
        margin-bottom: 6px;
        font-size: 15px;
        line-height: 1.4;
      }
      .consent button {
        flex: 1 1 0;
        min-height: 48px;
        padding: 0 14px;
        border: 0;
        border-radius: 24px;
        background: rgba(255, 255, 255, 0.15);
        font-size: 14px;
        font-weight: 600;
      }
      .consent button.yes {
        background: #fff;
        color: #111318;
      }

      /* ---------- Llamada entrante ---------- */
      .ring {
        display: flex;
        justify-content: space-between;
        padding: 0 16px 8px;
      }
      .ring__btn {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 10px;
        min-width: 88px;
        padding: 0;
        border: 0;
        background: none;
        font-size: 13px;
        font-weight: 600;
      }
      .ring__circle {
        display: grid;
        place-items: center;
        width: 72px;
        height: 72px;
        border-radius: 50%;
        font-size: 30px;
      }
      .answering {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 12px;
        min-height: 104px;
        font-size: 16px;
        font-weight: 600;
      }
      .answering__cancel {
        min-height: 48px;
        padding: 0 24px;
        border: 0;
        border-radius: 24px;
        background: rgba(255, 255, 255, 0.15);
        font-size: 14px;
        font-weight: 600;
      }
      .call-notice {
        position: fixed;
        left: 20px;
        right: 20px;
        bottom: calc(env(safe-area-inset-bottom, 0px) + 100px);
        z-index: 100000;
        margin: 0;
        padding: 14px 18px;
        border-radius: 16px;
        background: #111318;
        color: #fff;
        font-size: 14px;
        font-weight: 600;
        text-align: center;
        box-shadow: 0 12px 32px rgba(0, 0, 0, 0.28);
      }
      .hangup .ring__circle {
        background: #dc2626;
      }
      .accept .ring__circle {
        background: #15803d;
      }
      .ring__btn:active .ring__circle,
      .ctl:active .ctl__circle,
      .end:active {
        filter: brightness(0.9);
      }
      ion-icon.off {
        transform: rotate(135deg);
      }

      /* ---------- Controles ---------- */
      .panel {
        display: flex;
        flex-direction: column;
        gap: 16px;
        padding: 20px;
        border-radius: 32px;
        background: rgba(11, 31, 77, 0.4);
        -webkit-backdrop-filter: blur(24px);
        backdrop-filter: blur(24px);
      }
      .panel__row {
        display: flex;
        justify-content: center;
        gap: 20px;
      }
      .ctl {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 8px;
        width: 96px;
        padding: 0;
        border: 0;
        background: none;
        font-size: 12px;
        font-weight: 600;
        line-height: 1.25;
      }
      .ctl__circle {
        display: grid;
        place-items: center;
        width: 60px;
        height: 60px;
        border-radius: 50%;
        background: rgba(255, 255, 255, 0.15);
        font-size: 24px;
      }
      .ctl.is-off .ctl__circle {
        background: #fff;
        color: #111318;
      }
      .end {
        display: flex;
        align-items: center;
        justify-content: center;
        gap: 10px;
        width: 100%;
        height: 56px;
        padding: 0 20px;
        border: 0;
        border-radius: 28px;
        background: #dc2626;
        font-size: 16px;
        font-weight: 600;
      }
      .end ion-icon {
        font-size: 20px;
      }
      .ctl__label {
        white-space: nowrap;
      }
      .ctl--end .ctl__circle {
        background: #dc2626;
      }
      /* Reunión: barra flotante oscura con tres botones redondos iguales (micrófono, cámara, salir) */
      .is-meeting .panel {
        align-self: center;
        max-width: 100%;
        padding: 14px 22px;
        border-radius: 40px;
        background: rgba(42, 45, 53, 0.85);
      }
      .is-meeting .panel__row {
        gap: 18px;
      }
      .is-meeting .ctl {
        width: 68px;
        font-size: 11px;
        color: rgba(255, 255, 255, 0.8);
      }
      .is-meeting .ctl__circle {
        width: 56px;
        height: 56px;
      }
      .is-meeting .end {
        min-width: 200px;
      }

      /* Sin imagen todavía (cámara apagada o video en camino): avatar en vez del icono del sistema */
      .figure__avatar {
        position: absolute;
        inset: 0;
        margin: auto;
        display: grid;
        place-items: center;
        width: 96px;
        height: 96px;
        border-radius: 50%;
        background: #dcebff;
        color: #1466ff;
        font-size: 32px;
        font-weight: 700;
      }
      .audio-only .figure__avatar {
        display: none;
      }
      figure video {
        position: relative;
      }
      figure.remote video:not(.has-frames) {
        opacity: 0;
      }

      /* ---------- Minimizar / ventana flotante ---------- */
      .minimize {
        position: absolute !important;
        top: calc(env(safe-area-inset-top, 0px) + 14px);
        right: 16px;
        z-index: 5 !important;
        display: grid;
        place-items: center;
        width: 44px;
        height: 44px;
        padding: 0;
        border: 0;
        border-radius: 22px;
        background: rgba(255, 255, 255, 0.16);
        font-size: 22px;
      }
      .mini-face,
      .mini-bar {
        display: none;
      }
      .call-overlay.is-mini {
        inset: auto 12px calc(env(safe-area-inset-bottom, 0px) + 92px) auto;
        width: 124px;
        height: 178px;
        padding: 0;
        gap: 0;
        overflow: hidden;
        border-radius: 22px;
        border: 1.5px solid rgba(255, 255, 255, 0.85);
        box-shadow: 0 12px 32px rgba(0, 0, 0, 0.4);
        touch-action: none;
        cursor: pointer;
      }
      .is-mini > header,
      .is-mini > footer,
      .is-mini > .error,
      .is-mini > .recording,
      .is-mini > .waiting,
      .is-mini > .consent,
      .is-mini > .deco,
      .is-mini figure.self,
      .is-mini figcaption {
        display: none !important;
      }
      .is-mini > .videos {
        position: absolute;
        inset: 0;
        gap: 0;
        overflow: hidden;
      }
      .is-mini figure {
        min-height: 0;
        border-radius: 0;
      }
      .is-mini figure.audio-only {
        position: absolute;
        width: 1px;
        height: 1px;
        opacity: 0;
      }
      .is-mini .figure__avatar {
        width: 56px;
        height: 56px;
        font-size: 20px;
      }
      /* Sin video en la ventana flotante: iniciales, nombre y estado */
      .is-mini:not(:has(figure.remote:not(.audio-only))) > .mini-face {
        position: absolute;
        inset: 0;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 4px;
        padding: 10px 8px 44px;
      }
      .mini-face__avatar {
        display: grid;
        place-items: center;
        width: 52px;
        height: 52px;
        margin-bottom: 4px;
        border-radius: 50%;
        background: #dcebff;
        color: #1466ff;
        font-size: 18px;
        font-weight: 700;
      }
      .mini-face__title {
        max-width: 100%;
        overflow: hidden;
        font-size: 12px;
        font-weight: 600;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .mini-face__status {
        font-size: 10.5px;
        color: rgba(255, 255, 255, 0.75);
      }
      .is-mini > .mini-bar {
        position: absolute;
        left: 0;
        right: 0;
        bottom: 0;
        z-index: 3;
        display: flex;
        justify-content: space-between;
        padding: 6px 8px 8px;
        background: linear-gradient(180deg, transparent, rgba(0, 0, 0, 0.55));
      }
      .mini-bar__btn {
        display: grid;
        place-items: center;
        width: 36px;
        height: 36px;
        padding: 0;
        border: 0;
        border-radius: 18px;
        background: rgba(255, 255, 255, 0.22);
        font-size: 18px;
      }
      .mini-bar__btn.danger {
        background: #dc2626;
      }
    `,
  ],
})
export class SessionOverlayComponent implements OnDestroy {
  readonly calls = inject(MobileSessionService);
  private platform = inject(Platform);
  /** La sesión sigue en una ventana flotante mientras el usuario usa el resto de la app. */
  readonly mini = signal(false);
  /** Desplazamiento de la ventana flotante respecto a su esquina (se arrastra con el dedo). */
  readonly offset = signal({ x: 0, y: 0 });
  private backButton?: Subscription;
  private drag: { id: number; startX: number; startY: number; baseX: number; baseY: number; moved: boolean } | null = null;

  /** Una llamada entrante exige respuesta: no se puede minimizar hasta contestarla. */
  canMinimize(s: { phase: string }) {
    // Dentro de la app de iPhone el WebView es solo la sala: no hay app debajo a la que volver.
    return s.phase !== 'incoming' && !isEmbedded();
  }
  isMini(s: { phase: string }) {
    return this.mini() && !incomingRing.locked() && this.canMinimize(s) && !this.calls.consent();
  }
  async minimize() {
    // Detrás está el resto de la app: con el teléfono bloqueado primero hay que desbloquear
    if (incomingRing.locked()) {
      try {
        await incomingRing.unlock();
      } catch {
        return;
      }
    }
    if (this.calls.session()) this.mini.set(true);
  }
  expand() {
    this.mini.set(false);
    this.offset.set({ x: 0, y: 0 });
  }

  /** Botón atrás de Android: con la sesión a pantalla completa la minimiza en vez de salir de ella. */
  private hideNotice = effect((onCleanup) => {
    if (!this.calls.notice()) return;
    const timer = setTimeout(() => this.calls.notice.set(null), 4000);
    onCleanup(() => clearTimeout(timer));
  });
  private syncBackButton = effect(() => {
    const s = this.calls.session();
    const fullScreen = !!s && this.canMinimize(s) && !this.isMini(s);
    if (!s) {
      this.mini.set(false);
      this.offset.set({ x: 0, y: 0 });
    }
    if (fullScreen && !this.backButton) {
      this.backButton = this.platform.backButton.subscribeWithPriority(9999, () => this.minimize());
    } else if (!fullScreen && this.backButton) {
      this.backButton.unsubscribe();
      this.backButton = undefined;
    }
  });
  ngOnDestroy() {
    this.backButton?.unsubscribe();
  }

  dragStart(event: PointerEvent, s: { phase: string }) {
    if (!this.isMini(s) || (event.target as HTMLElement).closest('.mini-bar__btn')) return;
    const { x, y } = this.offset();
    this.drag = { id: event.pointerId, startX: event.clientX, startY: event.clientY, baseX: x, baseY: y, moved: false };
    (event.currentTarget as HTMLElement).setPointerCapture?.(event.pointerId);
  }
  dragMove(event: PointerEvent) {
    const d = this.drag;
    if (!d || d.id !== event.pointerId) return;
    const dx = event.clientX - d.startX;
    const dy = event.clientY - d.startY;
    if (!d.moved && Math.hypot(dx, dy) < 6) return;
    d.moved = true;
    // La ventana nace abajo a la derecha: solo se puede llevar hacia arriba y hacia la izquierda.
    const maxLeft = -(window.innerWidth - 124 - 24);
    const maxUp = -(window.innerHeight - 178 - 140);
    this.offset.set({
      x: Math.min(0, Math.max(maxLeft, d.baseX + dx)),
      y: Math.min(60, Math.max(maxUp, d.baseY + dy)),
    });
  }
  dragEnd(event: PointerEvent, s: { phase: string }) {
    const d = this.drag;
    if (!d || d.id !== event.pointerId) return;
    this.drag = null;
    // Un toque sin arrastre vuelve a pantalla completa.
    if (!d.moved && event.type === 'pointerup' && this.isMini(s)) this.expand();
  }

  constructor() {
    addIcons({
      chevronDownOutline,
      expandOutline,
      call,
      videocam,
      micOutline,
      micOffOutline,
      videocamOutline,
      videocamOffOutline,
      logOutOutline,
    });
  }
  initials(name: string | null | undefined) {
    const parts = (name ?? '').trim().split(/\s+/).filter(Boolean);
    return ((parts[0]?.[0] ?? '') + (parts.length > 1 ? parts[parts.length - 1][0] : '')).toUpperCase() || '·';
  }
  hasVideo(stream: MediaStream) { return stream.getVideoTracks().some(t => t.readyState === 'live'); }
  phase(value: string) {
    return (
      (
        {
          incoming: 'Llamada entrante',
          outgoing: 'Llamando…',
          joining: 'Entrando…',
          waiting: 'Sala de espera',
          active: 'En curso',
          reconnecting: 'Reconectando…',
        } as Record<string, string>
      )[value] ?? value
    );
  }
  async run(task: Promise<unknown>) {
    try {
      await task;
    } catch (e) {
      const message = e instanceof Error ? e.message : 'No se pudo completar la accion.';
      // Sin llamada en pantalla el error no se vería
      if (this.calls.session()) this.calls.error.set(message);
      else if (message !== SESSION_CHANGED) this.calls.notice.set(message);
    }
  }
}
