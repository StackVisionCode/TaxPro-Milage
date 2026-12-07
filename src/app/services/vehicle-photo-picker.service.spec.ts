import { TestBed } from '@angular/core/testing';
import { VehiclePhotoLocalError, VehiclePhotoPickerService } from './vehicle-photo-picker.service';

type PickerInternals = {
  camera: { takePhoto: jasmine.Spy; chooseFromGallery: jasmine.Spy };
  readBlob: (webPath: string) => Promise<Blob>;
};

async function pngBytes(): Promise<Blob> {
  const canvas = document.createElement('canvas');
  canvas.width = 4;
  canvas.height = 4;
  canvas.getContext('2d')!.fillRect(0, 0, 4, 4);
  return new Promise((resolve) => canvas.toBlob((blob) => resolve(blob!), 'image/png'));
}

async function localError(promise: Promise<unknown>): Promise<VehiclePhotoLocalError> {
  try {
    await promise;
  } catch (error) {
    return error as VehiclePhotoLocalError;
  }
  throw new Error('Expected a local error');
}

describe('VehiclePhotoPickerService', () => {
  let service: VehiclePhotoPickerService;
  let internals: PickerInternals;

  beforeEach(() => {
    service = TestBed.inject(VehiclePhotoPickerService);
    internals = service as unknown as PickerInternals;
    internals.camera = {
      takePhoto: jasmine.createSpy('takePhoto').and.resolveTo({ webPath: 'blob:camera', type: 'photo', saved: false }),
      chooseFromGallery: jasmine.createSpy('chooseFromGallery').and.resolveTo({ results: [{ webPath: 'blob:gallery' }] }),
    };
    spyOn(internals, 'readBlob').and.resolveTo(new Blob([new Uint8Array([255, 216, 255])], { type: 'image/jpeg' }));
  });

  it('asks the camera for 1600 px at quality 80 without metadata', async () => {
    const file = await service.pick('camera');
    expect(internals.camera.takePhoto).toHaveBeenCalledWith(
      jasmine.objectContaining({
        quality: 80,
        targetWidth: 1600,
        targetHeight: 1600,
        includeMetadata: false,
        correctOrientation: true,
      })
    );
    expect(internals.readBlob).toHaveBeenCalledWith('blob:camera');
    expect(file?.type).toBe('image/jpeg');
  });

  it('picks a single photo from the gallery', async () => {
    await service.pick('gallery');
    expect(internals.camera.chooseFromGallery).toHaveBeenCalledWith(
      jasmine.objectContaining({ allowMultipleSelection: false, quality: 80, targetWidth: 1600, targetHeight: 1600 })
    );
    expect(internals.readBlob).toHaveBeenCalledWith('blob:gallery');
  });

  it('treats a cancelled camera as no photo', async () => {
    internals.camera.takePhoto.and.rejectWith(new Error('User cancelled photos app'));
    expect(await service.pick('camera')).toBeNull();
  });

  it('keeps a jpeg, png or webp photo as it is', async () => {
    const webp = new Blob([new Uint8Array([1])], { type: 'image/webp' });
    const file = await service.prepare(webp);
    expect(file.type).toBe('image/webp');
    expect(file.size).toBe(1);
  });

  it('converts a heic photo to jpeg before uploading', async () => {
    const heic = new Blob([await pngBytes()], { type: 'image/heic' });
    const file = await service.prepare(heic);
    expect(file.type).toBe('image/jpeg');
    expect(file.name).toMatch(/\.jpg$/);
  });

  it('rejects a file that is not an image', async () => {
    const error = await localError(service.prepare(new Blob(['%PDF'], { type: 'application/pdf' })));
    expect(error.code).toBe('Vehicle.Photo.UnsupportedFormat');
  });

  it('rejects a photo larger than 8 MB without calling the server', async () => {
    const big = new Blob([new Uint8Array(8 * 1024 * 1024 + 1)], { type: 'image/jpeg' });
    const error = await localError(service.prepare(big));
    expect(error.code).toBe('Vehicle.Photo.TooLarge');
    expect(error.params['maxBytes']).toBe(8 * 1024 * 1024);
  });
});
