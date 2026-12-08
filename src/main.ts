import {
  enableProdMode,
  importProvidersFrom,
  inject,
  provideAppInitializer,
  provideZoneChangeDetection,
} from '@angular/core';
import { bootstrapApplication } from '@angular/platform-browser';
import { withPreloading, PreloadAllModules } from '@angular/router';
import { provideRouter, RouteReuseStrategy } from '@angular/router';
import {
  provideHttpClient,
  withInterceptors,
  withXhr,
} from '@angular/common/http';
import {
  IonicRouteStrategy,
  provideIonicAngular,
} from '@ionic/angular';
import { authInterceptor } from '../src/app/interceptors/auth.interceptor';
import { CustomerTokenService } from './app/services/customer-token.service';
import { Preferences } from '@capacitor/preferences';
import { setAppLanguage } from './app/i18n/app-messages';
import { routes } from './app/app.routes';
import { AppComponent } from './app/app.component';
import { environment } from './environments/environment';

if (environment.production) {
  enableProdMode();
}

bootstrapApplication(AppComponent, {
  providers: [
    provideZoneChangeDetection(),
    { provide: RouteReuseStrategy, useClass: IonicRouteStrategy },
    provideIonicAngular({
      mode: 'md',
      animated: true,
      rippleEffect: true,
    }),
    provideRouter(routes, withPreloading(PreloadAllModules)),
    provideHttpClient(withXhr(), withInterceptors([authInterceptor])),
    // La sesión se lee del almacén seguro antes de que arranquen guardas y servicios.
    provideAppInitializer(() => inject(CustomerTokenService).restore()),
    // Idioma elegido en Ajustes; español por defecto, como el resto de las pantallas.
    provideAppInitializer(async () => {
      setAppLanguage((await Preferences.get({ key: 'language' })).value || 'es');
    }),
  ],
}).catch((err) => console.error('Error iniciando la aplicación:', err));
