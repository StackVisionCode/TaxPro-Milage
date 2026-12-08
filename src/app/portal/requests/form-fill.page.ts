import { Component, OnDestroy, ViewChild, computed, effect, inject, signal, untracked } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { AlertController, IonContent, IonFooter, IonIcon, IonModal, NavController, Platform } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircle,
  alertCircleOutline,
  arrowBack,
  banOutline,
  chatboxEllipsesOutline,
  checkmarkCircle,
  checkmarkCircleOutline,
  cloudUploadOutline,
  closeCircleOutline,
  downloadOutline,
  ellipseOutline,
  hourglassOutline,
  listOutline,
  lockClosedOutline,
  radioButtonOn,
  refreshOutline,
  shieldCheckmarkOutline,
  timeOutline,
  warningOutline,
} from 'ionicons/icons';
import { Subscription } from 'rxjs';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { FilePickerSheetComponent } from './file-picker-sheet.component';
import { answerText, asList, asText, isInput, nonEmpty, propInt, propText } from './form-engine';
import { FormFieldComponent } from './form-field.component';
import { ConflictChoice, FormSession, StepState } from './form-session';
import { FormComponent, FormConsent, FormDetail, FormFieldComment, FormIssue, FormPage, FormSection } from './requests.model';
import { formatBytes, mediumDate } from './requests.logic';
import { RequestsService } from './requests.service';
import { REQUESTS_STYLES } from './requests.styles';
import { RequestsUi } from './requests-ui.service';
import { RichTextComponent } from './rich-text.component';

interface ReviewEntry {
  id: string;
  label: string;
  text: string;
  comments: FormFieldComment[];
}
interface ReviewGroup {
  page: FormPage;
  title: string;
  entries: ReviewEntry[];
}
interface FileTarget {
  component: FormComponent;
  rowId: string | null;
}

const STEP_VIEW: Record<StepState, { icon: string; tone: string; label: string }> = {
  attention: { icon: 'alert-circle-outline', tone: 'tone-warning', label: 'Requiere atención' },
  done: { icon: 'checkmark-circle', tone: 'tone-done', label: 'Completado' },
  current: { icon: 'radio-button-on', tone: 'tone-current', label: 'En curso' },
  untouched: { icon: 'ellipse-outline', tone: 'tone-neutral', label: 'Sin empezar' },
};

/**
 * Asistente de un formulario pedido por la oficina (`/portal/requests/forms/:id`; `PantallaFormulario` del iPhone):
 * pasos, autoguardado, adjuntos, consentimientos, conflictos entre dispositivos, revisión y envío.
 */
@Component({
  selector: 'app-portal-form-fill',
  standalone: true,
  imports: [
    IonContent,
    IonFooter,
    IonIcon,
    IonModal,
    InfinityLoaderComponent,
    FilePickerSheetComponent,
    FormFieldComponent,
    RichTextComponent,
  ],
  template: `<ion-content class="v2-content" [fullscreen]="true">
      <main class="v2-page">
        <div class="portal-top">
          <button
            type="button"
            class="v2-glass-btn"
            [attr.aria-label]="session.canEdit() ? 'Guardar y salir' : 'Volver'"
            [disabled]="leaving()"
            (click)="leave()"
          >
            <ion-icon name="arrow-back" aria-hidden="true" />
          </button>
          @if (showSteps()) {
          <button type="button" class="fp-steps" [attr.aria-label]="'Paso ' + stepNumber() + ' de ' + session.totalSteps() + '. Muestra todos los pasos'" (click)="stepsOpen.set(true)">
            @if (session.totalSteps() <= 8) {
            <span class="fp-steps__dots" aria-hidden="true">
              @for (step of stepList(); track step) {
              <i [class.is-done]="step < session.currentIndex()" [class.is-current]="step === session.currentIndex()"></i>
              }
            </span>
            } @else {
            <span class="rq-progress rq-progress--glass rq-progress--thin" aria-hidden="true"
              ><span [style.width.%]="(stepNumber() / session.totalSteps()) * 100"></span
            ></span>
            }
            <strong aria-hidden="true">{{ stepNumber() }} de {{ session.totalSteps() }}</strong>
          </button>
          }
        </div>

        @switch (session.phase()) { @case ('loading') {
        <div class="rq-stack" role="status" aria-label="Cargando tu formulario">
          <div class="v2-skeleton fp-skeleton-title"></div>
          @for (item of [1, 2, 3]; track item) {
          <div class="v2-skeleton fp-skeleton"></div>
          }
        </div>
        } @case ('denied') {
        <div class="v2-card">
          <div class="v2-empty">
            <ion-icon name="lock-closed-outline" aria-hidden="true" />
            <h3>Este formulario no está disponible</h3>
            <p>Comunícate con tu oficina de impuestos si crees que deberías tener acceso.</p>
          </div>
        </div>
        } @case ('error') {
        <div class="rq-retry">
          <div class="v2-banner" role="alert">
            <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>No pudimos cargar este formulario.</span>
          </div>
          <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="session.load()">
            <ion-icon name="refresh-outline" aria-hidden="true" />Reintentar
          </button>
        </div>
        } @case ('submitted') {
        <div class="v2-card fp-sent">
          <ion-icon name="checkmark-circle" aria-hidden="true" />
          <h2 class="v2-section-title">Ya se lo enviamos a tu oficina</h2>
          <p class="rq-text">Tus respuestas están guardadas y tu oficina de impuestos ya puede revisarlas.</p>
          <button type="button" class="v2-btn" (click)="close()"><ion-icon name="arrow-back" aria-hidden="true" />Volver a solicitudes</button>
        </div>
        } @default { @if (session.detail(); as detail) {
        <header class="v2-header">
          <div class="v2-header__text rq-grow">
            <h1 class="v2-title fp-title">{{ detail.title }}</h1>
            @if (subtitle(detail); as text) {
            <p class="v2-subtitle">{{ text }}</p>
            } @if (!session.readOnly()) {
            <div class="fp-save" role="status">
              @switch (session.saveState()) { @case ('saving') {
              <app-infinity-loader [size]="24" />
              } @case ('error') {
              <ion-icon class="is-error" name="alert-circle-outline" aria-hidden="true" />
              } @case ('conflict') {
              <ion-icon class="is-warning" name="warning-outline" aria-hidden="true" />
              } @case ('pending') {
              <ion-icon name="time-outline" aria-hidden="true" />
              } @default {
              <ion-icon class="is-ok" name="checkmark-circle-outline" aria-hidden="true" />
              } }
              <span [class.is-error]="session.saveState() === 'error'">{{ session.saveLabel() }}</span>
              @if (session.saveState() === 'error') {
              <button type="button" class="rq-link" (click)="session.retrySave()">Reintentar</button>
              }
            </div>
            }
          </div>
        </header>
        @if (session.copyFileId()) {
        <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="openingCopy()" (click)="downloadCopy()">
          @if (openingCopy()) {
          <app-infinity-loader [size]="28" />
          } @else {
          <ion-icon name="download-outline" aria-hidden="true" />Descargar una copia }
        </button>
        }

        <!-- Estado, mensaje de la oficina y cambios pedidos -->
        @switch (detail.status) { @case ('Submitted') {
        <div class="fp-strip rq-box rq-box--sky">
          <ion-icon name="hourglass-outline" aria-hidden="true" /><span><strong>Enviado</strong> — tu oficina lo está revisando.</span>
        </div>
        } @case ('Completed') {
        <div class="fp-strip rq-box rq-box--mint">
          <ion-icon name="checkmark-circle-outline" aria-hidden="true" /><span><strong>Completado por tu oficina.</strong></span>
        </div>
        } @case ('Cancelled') {
        <div class="fp-strip rq-box fp-strip--card">
          <ion-icon name="ban-outline" aria-hidden="true" /><span><strong>Tu oficina ya no necesita este formulario.</strong></span>
        </div>
        } } @if (detail.messageToClient) {
        <div class="fp-strip rq-box rq-box--sky">
          <ion-icon name="chatbox-ellipses-outline" aria-hidden="true" /><span class="fp-pre">{{ detail.messageToClient }}</span>
        </div>
        } @if (detail.status === 'Returned') {
        <div class="fp-strip rq-box rq-box--butter">
          <ion-icon name="alert-circle-outline" aria-hidden="true" />
          <span class="rq-stack rq-stack--tight">
            <strong class="fp-ink">Cambios solicitados</strong>
            @if (detail.review?.message; as message) {
            <span class="fp-pre fp-sub">{{ message }}</span>
            }
            <span class="fp-small">{{ session.comments().length === 1 ? '1 campo necesita tu atención.' : session.comments().length + ' campos necesitan tu atención.' }}</span>
          </span>
        </div>
        }

        <!-- Respuestas cambiadas aquí y en otro dispositivo -->
        @if (session.conflicts().length) {
        <section class="v2-card rq-stack">
          <div class="rq-head">
            <span class="v2-tile butter" aria-hidden="true"><ion-icon name="warning-outline" /></span>
            <div class="rq-head__body">
              <h2 class="rq-head__title">Elige qué respuestas conservar</h2>
              <p class="rq-text">Estas respuestas cambiaron en este dispositivo y en otro. Nada se guarda hasta que elijas, y mientras tanto el formulario es de solo lectura.</p>
            </div>
          </div>
          @for (conflict of session.conflicts(); track conflict.id) {
          <div class="rq-stack rq-stack--tight" role="radiogroup" [attr.aria-label]="conflict.label">
            <strong class="rq-text rq-text--strong">{{ conflict.label }}</strong>
            <button type="button" class="fp-choice" role="radio" [class.is-on]="choiceOf(conflict.id) === 'local'" [attr.aria-checked]="choiceOf(conflict.id) === 'local'" (click)="session.choose(conflict.id, 'local')">
              <span class="rq-caption">En este dispositivo</span>
              <strong>{{ conflict.localText }}</strong>
              <span class="fp-choice__action">Conservar este dispositivo</span>
            </button>
            <button type="button" class="fp-choice" role="radio" [class.is-on]="choiceOf(conflict.id) === 'remote'" [attr.aria-checked]="choiceOf(conflict.id) === 'remote'" (click)="session.choose(conflict.id, 'remote')">
              <span class="rq-caption">Guardado desde otro dispositivo</span>
              <strong>{{ conflict.remoteText }}</strong>
              <span class="fp-choice__action">Conservar la otra versión</span>
            </button>
          </div>
          }
          <button type="button" class="v2-btn v2-btn--sm" [disabled]="!session.conflictsChosen() || session.resolvingConflicts()" (click)="session.resolveConflicts()">
            {{ session.resolvingConflicts() ? 'Guardando…' : 'Guardar mis elecciones' }}
          </button>
        </section>
        }

        @if (session.activeConsent(); as consent) {
        <!-- Aviso de privacidad o consentimiento -->
        <section class="v2-card rq-stack">
          <p class="fp-eyebrow"><ion-icon name="shield-checkmark-outline" aria-hidden="true" />{{ consent.mode === 'acceptance' ? 'PRIVACIDAD Y CONSENTIMIENTO' : 'AVISO DE PRIVACIDAD' }}</p>
          <h2 class="rq-sheet__title">{{ consent.mode === 'acceptance' ? 'Revisa antes de continuar' : 'Cómo se usará tu información' }}</h2>
          <div class="rq-box"><app-rich-text [document]="consent.body" /></div>
          @if (consent.acceptanceText) {
          <p class="rq-text rq-text--strong">{{ consent.acceptanceText }}</p>
          }
          <p class="rq-caption">Aviso {{ consent.noticeKey }} · versión {{ consent.noticeVersionNumber }}</p>
          @if (consent.evidence?.outcome === 'Accepted') {
          <p class="fp-ok"><ion-icon name="checkmark-circle" aria-hidden="true" />Ya lo aceptaste</p>
          } @else {
          <button type="button" class="v2-btn v2-btn--sm" [disabled]="session.recordingConsent()" (click)="session.accept(consent)">{{ consentButton(consent) }}</button>
          }
          <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="consentBack(consent)">
            {{ session.isEntryConsent(consent) ? 'Volver a solicitudes' : 'Volver al formulario' }}
          </button>
        </section>
        } @else {
          @if (session.uploads().length || session.failed().length || session.scanStopped()) {
          <!-- Subidas de archivos -->
          <section class="v2-card rq-stack">
            <p class="fp-card-title"><ion-icon name="cloud-upload-outline" aria-hidden="true" />Subidas de archivos</p>
            @for (upload of session.uploads(); track upload.id) {
            <div class="rq-stack rq-stack--tight" role="status">
              <div class="rq-upload__row">
                <span class="rq-upload__name">{{ upload.name }}</span>
                <span class="rq-upload__state">{{ upload.scanning ? 'Escaneando…' : 'Subiendo ' + upload.percent + '%' }}</span>
              </div>
              <div class="rq-progress rq-progress--thin"><span [style.width.%]="upload.scanning ? 100 : upload.percent"></span></div>
            </div>
            } @if (session.scanStopped()) {
            <div class="fp-inline rq-box rq-box--sky">
              <span class="rq-grow">Algunos archivos siguen en escaneo. Puede tardar unos minutos; puedes salir y volver.</span>
              <button type="button" class="rq-link" (click)="session.recheckScans()">Volver a comprobar</button>
            </div>
            } @for (failed of session.failed(); track failed.id) {
            <div class="fp-inline rq-box rq-box--rose">
              <ion-icon name="close-circle-outline" aria-hidden="true" />
              <span class="rq-grow">{{ failed.file.name }} no se pudo aceptar.</span>
              <button type="button" class="rq-link" [attr.aria-label]="'Reintentar ' + failed.file.name" (click)="session.retry(failed)">Reintentar</button>
            </div>
            }
          </section>
          }

          @if (session.issues().length) {
          <section id="rq-issues" class="rq-box rq-box--rose fp-list" role="alert">
            <p class="fp-list__title"><ion-icon name="alert-circle-outline" aria-hidden="true" />Revisa estas respuestas</p>
            @for (issue of session.issues(); track $index) {
            <button type="button" (click)="goToIssue(issue)">{{ issue.componentId ? session.issueLabel(issue) + ': ' + issue.message : issue.message }}</button>
            }
          </section>
          }

          @if (session.readOnly() || session.inReview()) {
            @if (session.missingRequired().length) {
            <section class="rq-box rq-box--butter fp-list">
              <p class="fp-list__title">Faltan respuestas obligatorias</p>
              @for (missing of session.missingRequired(); track $index) {
              <button type="button" (click)="goToIssue(missing.issue)">{{ missing.label }}</button>
              }
            </section>
            }
            <!-- Revisar / solo lectura -->
            <section class="v2-section">
              <h2 class="v2-section-title">{{ reviewEditable() ? 'Revisa tus respuestas' : 'Tus respuestas' }}</h2>
              @if (reviewEditable()) {
              <p class="rq-text rq-text--muted fp-indent">Comprueba cada respuesta antes de enviar.</p>
              } @if (!reviewGroups().length) {
              <div class="v2-card"><p class="rq-text rq-text--muted">Todavía no hay respuestas para revisar.</p></div>
              } @for (group of reviewGroups(); track group.page.id) {
              <div class="v2-card rq-stack">
                <div class="fp-review-head">
                  <h3 class="rq-head__title rq-grow">{{ group.title }}</h3>
                  @if (reviewEditable()) {
                  <button type="button" class="rq-link" [attr.aria-label]="'Editar ' + group.title" (click)="session.goToPage(group.page.id)">Editar</button>
                  }
                </div>
                @for (entry of group.entries; track entry.id) {
                <div class="fp-answer">
                  <span class="rq-caption">{{ entry.label }}</span>
                  <strong>{{ entry.text }}</strong>
                  @for (comment of entry.comments; track $index) {
                  <span class="fp-answer__comment">{{ comment.comment }}</span>
                  }
                </div>
                }
              </div>
              }
            </section>
          } @else {
            @for (page of shownPages(); track page.id) {
            <section class="v2-section">
              <div class="fp-indent rq-stack rq-stack--tight">
                <h2 class="v2-section-title fp-flush">{{ page.title || 'Detalles del formulario' }}</h2>
                @if (page.description; as description) {
                <app-rich-text [document]="description" />
                }
              </div>
              @for (section of page.sections; track section.id) { @if (session.visibility().isVisible(section.id)) {
              <div class="v2-card fp-section">
                @if (section.title) {
                <h3 class="rq-head__title">{{ section.title }}</h3>
                } @if (section.description; as description) {
                <app-rich-text [document]="description" />
                } @if (section.repeat; as repeat) {
                  @if (session.prefilled(section.id)) {
                  <p class="rq-caption tone-info">Prellenado desde tu formulario anterior — revísalo</p>
                  }
                  @for (row of session.rowsOf(section.id); track row.rowId; let index = $index, count = $count) {
                  <div class="fp-row">
                    <div class="fp-review-head">
                      <strong class="rq-text rq-text--strong rq-grow fp-sub">{{ repeat.rowLabel || 'Fila' }} {{ index + 1 }}</strong>
                      @if (session.canEdit() && count > repeat.minRows) {
                      <button type="button" class="rq-link rq-link--danger" [attr.aria-label]="'Quitar ' + (repeat.rowLabel || 'Fila') + ' ' + (index + 1)" (click)="confirmRemoveRow(section, row.rowId)">Quitar</button>
                      }
                    </div>
                    @for (component of section.components; track component.id) { @if (session.visibility().isVisibleInRow(component.id, row.rowId)) {
                    <app-form-field [session]="session" [component]="component" [row]="row" (filesRequested)="fileTarget.set({ component: component, rowId: row.rowId })" />
                    } }
                  </div>
                  }
                  @if (session.canEdit() && session.rowsOf(section.id).length < repeat.maxRows) {
                  <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="session.addRow(section)">+ {{ repeat.addLabel || 'Agregar fila' }}</button>
                  }
                } @else {
                  @for (component of section.components; track component.id) { @if (session.visibility().isVisible(component.id)) {
                  <app-form-field [session]="session" [component]="component" (filesRequested)="fileTarget.set({ component: component, rowId: null })" />
                  } }
                }
              </div>
              } }
            </section>
            }
          }
        }
        } } }
      </main>
    </ion-content>

    @if (showFooter()) {
    <ion-footer class="ion-no-border fp-footer">
      <div class="fp-footer__row">
        @if (session.currentIndex() > 0) {
        <button type="button" class="v2-btn v2-btn--soft fp-footer__back" (click)="session.back()">Atrás</button>
        } @if (session.inReview()) {
        <button type="button" class="v2-btn" [disabled]="session.submitBlocked() || session.submitting()" (click)="askSubmit()">
          {{ session.submitting() ? 'Enviando…' : session.submitLabel() }}
        </button>
        } @else {
        <button type="button" class="v2-btn" [disabled]="session.editingLocked()" (click)="session.next()">Continuar</button>
        }
      </div>
    </ion-footer>
    }

    @if (session.submitting()) {
    <div class="fp-veil" role="alertdialog" aria-modal="true" aria-label="Enviando a tu oficina">
      <div class="fp-veil__card"><app-infinity-loader [size]="64" /><strong>Enviando a tu oficina…</strong></div>
    </div>
    }

    <ion-modal
      [isOpen]="stepsOpen()"
      [initialBreakpoint]="1"
      [breakpoints]="[0, 1]"
      [handle]="false"
      style="--height: auto; --border-radius: 32px 32px 0 0; --background: transparent"
      (didDismiss)="stepsOpen.set(false)"
    >
      <ng-template>
        <div class="v2-sheet rq-sheet">
          <h2 class="rq-sheet__title">Pasos del formulario</h2>
          <div class="rq-stack rq-stack--tight">
            @for (page of session.visiblePages(); track page.id; let index = $index) {
            <button type="button" class="fp-step" [class.is-current]="session.currentIndex() === index" [attr.aria-current]="session.currentIndex() === index ? 'step' : null" (click)="pickStep(index)">
              <ion-icon [class]="stepView(page, index).tone" [name]="stepView(page, index).icon" aria-hidden="true" />
              <span class="rq-grow">
                <strong>{{ page.title || 'Paso ' + (index + 1) }}</strong>
                <span [class]="'fp-step__state ' + stepView(page, index).tone">{{ stepView(page, index).label }}</span>
              </span>
            </button>
            }
            <hr class="fp-rule" aria-hidden="true" />
            <button type="button" class="fp-step" [class.is-current]="session.inReview()" [attr.aria-current]="session.inReview() ? 'step' : null" (click)="pickStep(session.reviewIndex())">
              <ion-icon class="tone-neutral" name="list-outline" aria-hidden="true" />
              <span class="rq-grow"><strong>Revisar</strong></span>
            </button>
          </div>
        </div>
      </ng-template>
    </ion-modal>

    <app-file-picker-sheet
      [open]="!!fileTarget()"
      [title]="fileTitle()"
      [hint]="fileHint()"
      [multiple]="fileMax() > 1"
      [accept]="fileAccept()"
      (picked)="onFiles($event)"
      (closed)="fileTarget.set(null)"
    />`,
  styles: [
    REQUESTS_STYLES,
    `
      .v2-glass-btn:disabled { opacity: 0.5; }
      .fp-title { font-size: 26px; overflow-wrap: anywhere; }
      .fp-indent { padding: 0 4px; }
      .fp-flush { padding: 0; }
      .fp-ink { color: var(--v2-ink); }
      .fp-sub { color: var(--v2-sub); }
      .fp-small { font-size: 12px; }
      .fp-pre { white-space: pre-line; overflow-wrap: anywhere; }
      .fp-skeleton-title { width: 220px; min-height: 44px; border-radius: 12px; }
      .fp-skeleton { min-height: 130px; }

      .fp-steps {
        flex: 1 1 auto;
        min-width: 0;
        display: flex;
        align-items: center;
        gap: 12px;
        min-height: 44px;
        padding: 0 0 0 6px;
        border: 0;
        background: none;
        font-family: inherit;
      }
      .fp-steps strong { flex: 0 0 auto; font-size: 13px; font-weight: 600; color: var(--v2-sub); font-variant-numeric: tabular-nums; }
      .fp-steps__dots { flex: 1 1 auto; display: flex; justify-content: center; gap: 5px; }
      .fp-steps__dots i { flex: 1 1 0; max-width: 28px; height: 5px; border-radius: 3px; background: rgba(255, 255, 255, 0.75); }
      .fp-steps__dots i.is-done { background: var(--v2-primary); }
      .fp-steps__dots i.is-current { background: #7fb0ff; }

      .fp-save { display: flex; align-items: center; gap: 6px; min-height: 28px; font-size: 13px; font-weight: 600; color: var(--v2-sub); }
      .fp-save ion-icon { font-size: 16px; color: var(--v2-muted); }
      .fp-save .is-ok { color: var(--v2-green); }
      .fp-save .is-warning { color: var(--v2-butter-ink); }
      .fp-save .is-error { color: var(--v2-red); }

      .fp-strip { display: flex; align-items: flex-start; gap: 10px; }
      .fp-strip > ion-icon { flex: 0 0 auto; font-size: 18px; margin-top: 1px; }
      .fp-strip--card { background: var(--v2-card); color: var(--v2-sub); }
      .fp-inline { display: flex; align-items: center; gap: 10px; padding-top: 4px; padding-bottom: 4px; font-size: 12px; font-weight: 500; }
      .fp-inline > ion-icon { flex: 0 0 auto; font-size: 16px; }

      .fp-eyebrow { display: flex; align-items: center; gap: 6px; margin: 0; font-size: 12px; font-weight: 600; color: var(--v2-primary); }
      .fp-eyebrow ion-icon { font-size: 16px; }
      .fp-ok { display: flex; align-items: center; gap: 6px; margin: 0; font-size: 13px; font-weight: 600; color: var(--v2-green); }
      .fp-card-title { display: flex; align-items: center; gap: 8px; margin: 0; font-size: 13px; font-weight: 600; color: var(--v2-ink); }
      .fp-card-title ion-icon { font-size: 18px; }

      .fp-choice {
        display: flex;
        flex-direction: column;
        gap: 3px;
        width: 100%;
        padding: 12px;
        border: 1.5px solid transparent;
        border-radius: 12px;
        background: var(--v2-bg);
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 13px;
        text-align: left;
        overflow-wrap: anywhere;
      }
      .fp-choice.is-on { border-color: var(--v2-primary); background: var(--v2-primary-soft); }
      .fp-choice__action { margin-top: 2px; font-size: 12px; font-weight: 600; color: var(--v2-primary); }

      .fp-list { display: flex; flex-direction: column; gap: 2px; font-weight: 500; scroll-margin-top: 90px; }
      .fp-list__title { display: flex; align-items: center; gap: 6px; margin: 0 0 4px; font-weight: 600; }
      .fp-list__title ion-icon { font-size: 16px; }
      .fp-list button {
        min-height: 32px;
        padding: 4px 0;
        border: 0;
        background: none;
        color: inherit;
        font-family: inherit;
        font-size: 13px;
        text-align: left;
        text-decoration: underline;
      }

      .fp-section { display: flex; flex-direction: column; gap: 16px; }
      .fp-row { display: flex; flex-direction: column; gap: 14px; padding: 14px; border: 1.5px solid var(--v2-line); border-radius: 16px; }
      .fp-review-head { display: flex; align-items: center; gap: 8px; }
      .fp-answer { display: flex; flex-direction: column; align-items: flex-start; gap: 3px; }
      .fp-answer strong { font-size: 13px; font-weight: 600; color: var(--v2-ink); overflow-wrap: anywhere; white-space: pre-line; }
      .fp-answer__comment { padding: 6px 10px; border-radius: 10px; background: var(--v2-butter); color: var(--v2-butter-ink); font-size: 12px; }

      .fp-sent { display: flex; flex-direction: column; align-items: center; gap: 12px; margin-top: 24px; padding: 24px; text-align: center; }
      .fp-sent > ion-icon { font-size: 56px; color: #16a34a; }
      .fp-sent .v2-btn { margin-top: 8px; }

      .fp-footer { background: rgba(244, 245, 247, 0.86); -webkit-backdrop-filter: blur(16px); backdrop-filter: blur(16px); }
      .fp-footer__row { display: flex; gap: 8px; padding: 10px var(--v2-gutter) calc(8px + var(--ion-safe-area-bottom, 0px)); }
      .fp-footer__back { flex: 0 0 auto; width: auto; padding: 0 24px; background: var(--v2-card); }

      .fp-veil {
        position: fixed;
        inset: 0;
        z-index: 1000;
        display: flex;
        align-items: center;
        justify-content: center;
        background: rgba(17, 19, 24, 0.35);
      }
      .fp-veil__card {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 14px;
        padding: 28px;
        border-radius: 28px;
        background: var(--v2-card);
        color: var(--v2-ink);
        font-size: 16px;
      }

      .fp-step {
        display: flex;
        align-items: center;
        gap: 12px;
        width: 100%;
        min-height: 52px;
        padding: 6px 12px;
        border: 0;
        border-radius: 12px;
        background: none;
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 16px;
        text-align: left;
      }
      .fp-step.is-current { background: var(--v2-primary-soft); }
      .fp-step > ion-icon { flex: 0 0 auto; font-size: 20px; }
      .fp-step strong { display: block; font-weight: 500; overflow-wrap: anywhere; }
      .fp-step.is-current strong { font-weight: 600; }
      .fp-step__state { display: block; font-size: 12px; }
      .tone-done { color: var(--v2-green); }
      .tone-current { color: var(--v2-primary); }
      .fp-rule { width: 100%; height: 1px; margin: 4px 0; border: 0; background: var(--v2-line); }
    `,
  ],
})
export class FormFillPage implements OnDestroy {
  private service = inject(RequestsService);
  private ui = inject(RequestsUi);
  private alerts = inject(AlertController);
  private nav = inject(NavController);
  private platform = inject(Platform);

  @ViewChild(IonContent) private content?: IonContent;

  readonly session = new FormSession(
    inject(ActivatedRoute).snapshot.paramMap.get('id') ?? '',
    this.service,
    (text, isError) => void this.ui.toast(text, isError),
  );

  readonly stepsOpen = signal(false);
  readonly leaving = signal(false);
  readonly openingCopy = signal(false);
  readonly fileTarget = signal<FileTarget | null>(null);
  private backButton: Subscription | null = null;
  private closed = false;

  readonly showSteps = computed(
    () => this.session.phase() === 'ready' && !this.session.readOnly() && !this.session.activeConsent(),
  );
  readonly showFooter = this.showSteps;
  readonly stepNumber = computed(() => Math.min(this.session.currentIndex() + 1, this.session.totalSteps()));
  readonly stepList = computed(() => Array.from({ length: Math.max(this.session.totalSteps(), 1) }, (_, index) => index));
  /** En una sola página se ven todas; en el asistente, la del paso actual. */
  readonly shownPages = computed<FormPage[]>(() => {
    if (!this.session.isWizard()) return this.session.visiblePages();
    const page = this.session.currentPage();
    return page ? [page] : [];
  });
  readonly reviewEditable = computed(() => !this.session.readOnly() && this.session.isWizard());

  /** Todas las respuestas por página (`dc-answers-view`). */
  readonly reviewGroups = computed<ReviewGroup[]>(() => {
    const session = this.session;
    const visibility = session.visibility();
    const answers = session.answers();
    const groups: ReviewGroup[] = [];
    session.visiblePages().forEach((page, index) => {
      const entries: ReviewEntry[] = [];
      for (const section of page.sections) {
        if (!visibility.isVisible(section.id)) continue;
        const inputs = section.components.filter(isInput);
        if (!section.repeat) {
          for (const component of inputs) {
            if (!visibility.isVisible(component.id)) continue;
            entries.push({
              id: component.id,
              label: nonEmpty(component.label) ?? 'Campo sin título',
              text: answerText(component, answers.values[component.id], session.attachmentsOf(component.id, null)),
              comments: session.commentsOf(component.id, null),
            });
          }
          continue;
        }
        const rowLabel = nonEmpty(section.repeat.rowLabel) ?? 'Fila';
        session.rowsOf(section.id).forEach((row, position) => {
          for (const component of inputs) {
            if (!visibility.isVisibleInRow(component.id, row.rowId)) continue;
            entries.push({
              id: `${component.id}|${row.rowId}`,
              label: `${rowLabel} ${position + 1} · ${nonEmpty(component.label) ?? 'Campo sin título'}`,
              text: answerText(component, row.values[component.id], session.attachmentsOf(component.id, row.rowId)),
              comments: session.commentsOf(component.id, row.rowId),
            });
          }
        });
      }
      if (entries.length) groups.push({ page, title: nonEmpty(page.title) ?? `Paso ${index + 1}`, entries });
    });
    return groups;
  });

  readonly fileMax = computed(() => {
    const target = this.fileTarget();
    return target ? propInt(target.component, 'maxFiles', 5) : 1;
  });
  readonly fileTitle = computed(() => nonEmpty(this.fileTarget()?.component.label) ?? 'Agregar archivos');
  readonly fileHint = computed(() => {
    const target = this.fileTarget();
    if (!target) return null;
    const maximum = this.fileMax();
    return propText(target.component, 'instructions') ?? `Hasta ${maximum} ${maximum === 1 ? 'archivo' : 'archivos'}`;
  });
  /** `allowedTypes` del campo (extensiones, tipos MIME o `image/*`) como `accept` del selector. */
  readonly fileAccept = computed(() => {
    const types = asList(this.fileTarget()?.component.props?.['allowedTypes']) ?? [];
    return types
      .map((type) => asText(type))
      .filter((type): type is string => !!type)
      .join(',');
  });

  constructor() {
    addIcons({
      alertCircle,
      alertCircleOutline,
      arrowBack,
      banOutline,
      chatboxEllipsesOutline,
      checkmarkCircle,
      checkmarkCircleOutline,
      cloudUploadOutline,
      closeCircleOutline,
      downloadOutline,
      ellipseOutline,
      hourglassOutline,
      listOutline,
      lockClosedOutline,
      radioButtonOn,
      refreshOutline,
      shieldCheckmarkOutline,
      timeOutline,
      warningOutline,
    });
    // Cada paso empieza arriba
    let lastIndex = 0;
    effect(() => {
      const index = this.session.currentIndex();
      if (index === lastIndex) return;
      lastIndex = index;
      untracked(() => void this.content?.scrollToTop(200));
    });
    // Los errores de validación quedan a la vista
    effect(() => {
      if (this.session.issues().length) this.scrollTo('rq-issues', 'start');
    });
    void this.session.load();
  }

  ionViewDidEnter(): void {
    // El botón físico de Android guarda antes de salir, igual que la flecha
    this.backButton = this.platform.backButton.subscribeWithPriority(10, () => {
      if (this.stepsOpen()) this.stepsOpen.set(false);
      else if (this.fileTarget()) this.fileTarget.set(null);
      else if (!this.session.submitting()) void this.leave();
    });
  }

  ionViewWillLeave(): void {
    this.backButton?.unsubscribe();
    this.backButton = null;
    this.finish();
  }

  ngOnDestroy(): void {
    this.backButton?.unsubscribe();
    this.finish();
  }

  /** Al cerrar: último guardado y, de vuelta en la bandeja, el avance y los conteos al día. */
  private finish(): void {
    if (this.closed) return;
    this.closed = true;
    this.session.stop();
    this.service.notifyChange();
  }

  // ---------- Salida ----------

  close(): void {
    void this.nav.navigateBack('/portal/requests');
  }

  async leave(): Promise<void> {
    if (this.leaving()) return;
    if (this.session.phase() !== 'ready' || this.session.readOnly()) return this.close();
    this.leaving.set(true);
    const saved = await this.session.saveToLeave();
    this.leaving.set(false);
    if (saved) return this.close();
    const alert = await this.alerts.create({
      header: '¿Salir sin guardar?',
      message: 'Algunos de tus últimos cambios no se guardaron. Si sales ahora, se perderán.',
      buttons: [
        { text: 'Quedarme', role: 'cancel' },
        { text: 'Salir de todos modos', role: 'destructive', handler: () => this.close() },
      ],
    });
    await alert.present();
  }

  // ---------- Encabezado ----------

  subtitle(detail: FormDetail): string | null {
    const parts: string[] = [];
    if (this.showSteps()) {
      parts.push(`${this.session.stepTitle()} · paso ${this.session.currentIndex() + 1} de ${this.session.totalSteps()}`);
    }
    const due = mediumDate(detail.dueOn ?? detail.dueAtUtc);
    if (due) parts.push(`Vence el ${due}`);
    return parts.length ? parts.join(' · ') : null;
  }

  async downloadCopy(): Promise<void> {
    if (this.openingCopy()) return;
    this.openingCopy.set(true);
    const link = await this.session.copyLink();
    if (link) await this.ui.openUrl(link);
    this.openingCopy.set(false);
  }

  // ---------- Pasos ----------

  stepView(page: FormPage, index: number): { icon: string; tone: string; label: string } {
    return STEP_VIEW[this.session.stepState(page, index)];
  }

  pickStep(index: number): void {
    this.stepsOpen.set(false);
    void this.session.goTo(index);
  }

  async goToIssue(issue: FormIssue): Promise<void> {
    const anchor = await this.session.goToIssue(issue);
    if (anchor) this.scrollTo(anchor, 'center');
  }

  private scrollTo(id: string, block: ScrollLogicalPosition): void {
    setTimeout(() => document.getElementById(id)?.scrollIntoView({ behavior: 'smooth', block }), 80);
  }

  // ---------- Conflictos y consentimientos ----------

  choiceOf(conflictId: string): ConflictChoice | null {
    return this.session.choices()[conflictId] ?? null;
  }

  consentButton(consent: FormConsent): string {
    if (this.session.recordingConsent()) return 'Registrando…';
    if (consent.mode !== 'acceptance') return 'Continuar';
    return nonEmpty(consent.acceptanceText) ?? 'Acepto y continúo';
  }

  consentBack(consent: FormConsent): void {
    // El de entrada no se puede saltar: volver es salir del formulario
    if (this.session.isEntryConsent(consent)) this.close();
    else this.session.closeConsent();
  }

  // ---------- Filas y archivos ----------

  async confirmRemoveRow(section: FormSection, rowId: string): Promise<void> {
    const alert = await this.alerts.create({
      header: '¿Quitar esta fila?',
      message: 'Las respuestas de esta fila se quitarán.',
      buttons: [
        { text: 'Cancelar', role: 'cancel' },
        { text: 'Quitar fila', role: 'destructive', handler: () => this.session.removeRow(rowId, section) },
      ],
    });
    await alert.present();
  }

  onFiles(files: File[]): void {
    const target = this.fileTarget();
    this.fileTarget.set(null);
    if (!target) return;
    const maximum = propInt(target.component, 'maxFiles', 5);
    // El tope del campo lo fija quien diseñó el formulario
    const limit = propInt(target.component, 'maxFileBytes', 10 * 1024 * 1024);
    const accepted = files.filter((file) => file.size <= limit);
    if (accepted.length < files.length) {
      void this.ui.toast(`Se omitieron los archivos de más de ${formatBytes(limit)}.`, true);
    }
    if (!accepted.length) return;
    void this.session.upload(maximum > 1 ? accepted : accepted.slice(0, 1), target.component.id, target.rowId);
  }

  // ---------- Envío ----------

  async askSubmit(): Promise<void> {
    if (!this.session.requestSubmit()) return;
    const alert = await this.alerts.create({
      header: '¿Enviar a tu oficina de impuestos?',
      message:
        'Puedes revisar tus respuestas ahora. Después de enviarlo, tu oficina tendrá que devolverte el formulario para que puedas editarlo otra vez.',
      buttons: [
        { text: 'Cancelar', role: 'cancel' },
        { text: 'Enviar formulario', handler: () => void this.session.submit() },
      ],
    });
    await alert.present();
  }
}
