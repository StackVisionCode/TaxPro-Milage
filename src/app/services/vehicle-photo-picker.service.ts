import { Injectable } from '@angular/core';
import { Camera, MediaTypeSelection } from '@capacitor/camera';

export type VehiclePhotoSource = 'camera' | 'gallery';

/** Rechazo local, antes de llamar al servidor; `code` usa los mismos códigos del backend. */
export class VehiclePhotoLocalError extends Error {
  constructor(
    readonly code: string,
    readonly params: Record<string, number> = {}
  ) {
    super(code);
  }
}

export const VEHICLE_PHOTO_MAX_BYTES = 8 * 1024 * 1024;
const ACCEPTED_TYPES: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };
const JPEG_QUALITY = 0.8;

// Mismas opciones para cámara y galería: 1600 px, calidad 80, sin metadatos (el servidor quita el EXIF).
const CAPTURE_OPTIONS = {
  quality: 80,
  targetWidth: 1600,
  targetHeight: 1600,
  correctOrientation: true,
  includeMetadata: false,
  editable: 'in-app' as const,
};

@Injectable({ providedIn: 'root' })
export class VehiclePhotoPickerService {
  protected camera: Pick<typeof Camera, 'takePhoto' | 'chooseFromGallery'> = Camera;

  /** Abre la cámara o la galería; null si el usuario cancela. */
  async pick(source: VehiclePhotoSource): Promise<File | null> {
    let webPath: string | undefined;
    try {
      const result =
        source === 'camera'
          ? await this.camera.takePhoto(CAPTURE_OPTIONS)
          : (
              await this.camera.chooseFromGallery({
                ...CAPTURE_OPTIONS,
                mediaType: MediaTypeSelection.Photo,
                allowMultipleSelection: false,
              })
            ).results[0];
      webPath = result?.webPath;
    } catch (error) {
      if (isCancellation(error)) return null;
      throw error;
    }
    if (!webPath) return null;
    return this.prepare(await this.readBlob(webPath));
  }

  /** Deja la imagen lista para subir: JPEG/PNG/WebP tal cual; HEIC u otro formato, a JPEG. */
  async prepare(blob: Blob): Promise<File> {
    let image = blob;
    if (!ACCEPTED_TYPES[blob.type]) {
      if (blob.type && !blob.type.startsWith('image/')) throw new VehiclePhotoLocalError('Vehicle.Photo.UnsupportedFormat');
      image = await this.toJpeg(blob);
    }
    if (image.size > VEHICLE_PHOTO_MAX_BYTES)
      throw new VehiclePhotoLocalError('Vehicle.Photo.TooLarge', { maxBytes: VEHICLE_PHOTO_MAX_BYTES });
    return new File([image], `vehicle.${ACCEPTED_TYPES[image.type]}`, { type: image.type });
  }

  protected async readBlob(webPath: string): Promise<Blob> {
    const response = await fetch(webPath);
    return response.blob();
  }

  // Convierte con el decodificador del WebView (canvas); sin dependencias nuevas.
  private async toJpeg(blob: Blob): Promise<Blob> {
    const source = URL.createObjectURL(blob);
    try {
      const img = new Image();
      img.src = source;
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = img.naturalWidth;
      canvas.height = img.naturalHeight;
      canvas.getContext('2d')!.drawImage(img, 0, 0);
      const jpeg = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, 'image/jpeg', JPEG_QUALITY));
      if (!jpeg) throw new Error('JPEG encoding failed');
      return jpeg;
    } catch {
      throw new VehiclePhotoLocalError('Vehicle.Photo.UnsupportedFormat');
    } finally {
      URL.revokeObjectURL(source);
    }
  }
}

function isCancellation(error: unknown): boolean {
  const message = error instanceof Error ? error.message : String(error ?? '');
  return /cancel/i.test(message);
}
