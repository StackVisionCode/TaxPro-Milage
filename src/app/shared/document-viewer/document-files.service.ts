import { Injectable, inject } from '@angular/core';
import { Capacitor, CapacitorHttp, registerPlugin } from '@capacitor/core';
import { ToastController } from '@ionic/angular';

interface DescargasPlugin {
  guardar(options: { url: string; nombre: string; tipo?: string }): Promise<void>;
}
const plugin = registerPlugin<DescargasPlugin>('Descargas');

/** Trae y guarda archivos sin salir de la app: nunca se abre el navegador ni se ve el enlace. */
@Injectable({ providedIn: 'root' })
export class DocumentFilesService {
  private readonly toasts = inject(ToastController);

  /** El archivo en memoria, para mostrarlo. No queda copia en el teléfono. */
  async read(url: string): Promise<Blob> {
    assertWeb(url);
    let response: Response;
    try {
      response = await fetch(url);
    } catch (error) {
      // El almacén puede no aceptar el origen de la app: la petición nativa no pasa por esa regla
      if (!Capacitor.isNativePlatform()) throw error;
      const native = await CapacitorHttp.get({ url, responseType: 'blob' });
      if (native.status < 200 || native.status > 299) throw new Error(`HTTP ${native.status}`);
      return (await fetch(`data:application/octet-stream;base64,${native.data}`)).blob();
    }
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    return response.blob();
  }

  /** Guarda el archivo en las Descargas del teléfono y lo avisa. */
  async save(url: string, name: string, contentType?: string | null): Promise<void> {
    assertWeb(url);
    let message = 'Archivo descargado.';
    if (Capacitor.isPluginAvailable('Descargas')) {
      await plugin.guardar({ url, nombre: name, tipo: contentType ?? undefined });
      message = 'Guardado en Descargas, carpeta TaxOffix.';
    } else {
      const local = URL.createObjectURL(await this.read(url));
      const link = document.createElement('a');
      link.href = local;
      link.download = name;
      link.click();
      setTimeout(() => URL.revokeObjectURL(local), 1000);
    }
    const toast = await this.toasts.create({ message, duration: 4000, position: 'bottom', color: 'dark' });
    await toast.present();
  }
}

function assertWeb(url: string): void {
  if (!/^https?:$/.test(new URL(url).protocol)) throw new Error('Enlace no válido');
}
