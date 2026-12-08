import { RouterLink } from '@angular/router';
/**
 * TaxOffix - Página de Tabs
 * ================================
 * Contenedor principal con la barra de navegación inferior.
 * Incluye 4 tabs:
 * - Dashboard: Estadísticas y resumen
 * - Tracking: Iniciar/detener tracking GPS
 * - Historial: Ver recorridos anteriores
 * - Perfil: Configuración del usuario
 */

import { Component, ChangeDetectionStrategy, inject } from '@angular/core';
import { PortalSummaryService } from '../../portal/summary/portal-summary.service';
import {
  IonTabs,
  IonTabBar,
  IonTabButton,
  IonIcon,
  IonLabel,
  IonBadge,
} from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  homeOutline,
  home,
  navigateOutline,
  navigate,
  timeOutline,
  time,
  personOutline,
  person,
  settingsOutline,
  settings,
  settingsSharp,
  chatbubblesOutline,
  gridOutline,
} from 'ionicons/icons';

@Component({
  selector: 'app-tabs',
  standalone: true,
  imports: [RouterLink, IonTabs, IonTabBar, IonTabButton, IonIcon, IonLabel, IonBadge],
  templateUrl: './tabs.page.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './tabs.page.scss',
})
export class TabsPage {
  /** Contadores del portal para las insignias de Chat y Más (como en la app de iPhone). */
  readonly summary = inject(PortalSummaryService);

  constructor() {
    void this.summary.refresh();
    // Registrar iconos
    addIcons({
      homeOutline,
      home,
      navigateOutline,
      navigate,
      timeOutline,
      time,
      personOutline,
      person,
      settingsOutline,
      settings,
      settingsSharp,
      chatbubblesOutline,
      gridOutline,
    });
  }
}
