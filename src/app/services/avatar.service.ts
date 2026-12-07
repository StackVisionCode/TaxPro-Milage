import { Injectable, inject } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { firstValueFrom } from 'rxjs';
import { environment } from '../../environments/environment';
import { CustomerTokenService } from './customer-token.service';

/**
 * Fotos de perfil (`GET /storage/avatars/{fileId}`).
 *
 * El portal web las pide por URL directa porque corre en el subdominio de la oficina, que es lo que
 * identifica al tenant. La app habla con el host general de la API, así que un `<img src>` sin
 * sesión no resuelve la oficina y la foto no llega. Aquí se descarga con el token del cliente y se
 * entrega como URL local (`blob:`), lista para un `<img>`.
 */
@Injectable({ providedIn: 'root' })
export class AvatarService {
  private http = inject(HttpClient);
  private tokens = inject(CustomerTokenService);
  private cache = new Map<string, Promise<string | null>>();

  /** URL local de la foto, o null si no hay o no se pudo cargar (mostrar iniciales/avatar por defecto). */
  load(fileId: string | null | undefined): Promise<string | null> {
    if (!fileId) return Promise.resolve(null);
    const claims = this.tokens.decodeToken();
    const key = (claims?.tenant_id ?? '') + ':' + fileId;
    let pending = this.cache.get(key);
    if (!pending) {
      pending = firstValueFrom(
        this.http.get(environment.apiUrl + '/storage/avatars/' + encodeURIComponent(fileId), {
          responseType: 'blob',
        })
      )
        .then((blob) => (blob.size ? URL.createObjectURL(blob) : null))
        .catch(() => {
          // No se cachea el fallo: la próxima vez se reintenta.
          this.cache.delete(key);
          return null;
        });
      this.cache.set(key, pending);
    }
    return pending;
  }
}
