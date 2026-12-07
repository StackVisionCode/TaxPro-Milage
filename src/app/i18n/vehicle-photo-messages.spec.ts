import { HttpErrorResponse } from '@angular/common/http';
import { readProblem } from '../services/api-problem';
import { setAppLanguage } from './app-messages';
import { vehiclePhotoErrorMessage, vehiclePhotoFailureMessage } from './vehicle-photo-messages';

const problem = (status: number, code?: string, params?: Record<string, unknown>) =>
  readProblem(new HttpErrorResponse({ status, error: code ? { code, message: 'server text', params } : null }));

describe('VehiclePhotoMessages', () => {
  afterEach(() => setAppLanguage('en'));

  it('shows the message of every upload error code', () => {
    setAppLanguage('en');
    const expected: [string, number, Record<string, unknown> | undefined, string][] = [
      ['Vehicle.Photo.Empty', 400, undefined, 'Choose a photo to upload.'],
      ['Vehicle.Photo.TooLarge', 413, { maxBytes: 8388608 }, 'This photo is too large. The maximum size is 8 MB.'],
      ['Vehicle.Photo.UnsupportedFormat', 400, undefined, "This file type isn't supported. Use a JPEG, PNG or WebP image."],
      ['Vehicle.Photo.Animated', 400, undefined, "Animated images aren't supported."],
      ['Vehicle.Photo.TooManyPixels', 400, { maxPixels: 40000000, maxSide: 12000 }, 'This image is too big to process. Choose a smaller one.'],
      ['Vehicle.Photo.TooSmall', 400, { minSide: 200 }, 'This image is too small. Use one at least 200 pixels wide.'],
      ['Vehicle.Photo.Corrupt', 400, undefined, "This image is damaged and can't be opened."],
      ['Vehicle.Photo.StorageUnavailable', 503, undefined, "We couldn't save the photo right now. Try again."],
      ['Vehicle.Photo.NotFound', 404, undefined, 'This vehicle has no photo.'],
      ['Vehicle.Photo.ExternalUrlNotAllowed', 400, undefined, "Web addresses can't be used as a vehicle photo."],
      ['Vehicle.LimitReached', 409, { max: 10 }, "You've reached the limit of 10 vehicles."],
      ['Vehicle.NotFound', 404, undefined, 'Vehicle was not found.'],
    ];
    for (const [code, status, params, text] of expected)
      expect(vehiclePhotoErrorMessage(problem(status, code, params))).withContext(code).toBe(text);
  });

  it('never shows the server text and answers in Spanish', () => {
    setAppLanguage('es');
    expect(vehiclePhotoErrorMessage(problem(409, 'Vehicle.LimitReached', { max: 10 }))).toBe(
      'Llegaste al límite de 10 vehículos.'
    );
    const unknown = vehiclePhotoErrorMessage(problem(400, 'Unknown.Code'));
    expect(unknown).not.toBe('');
    expect(unknown).not.toContain('server text');
  });

  it('answers a burst of uploads and a lost connection with their own messages', () => {
    setAppLanguage('en');
    expect(vehiclePhotoErrorMessage(problem(429))).toBe('Too many attempts. Try again in a minute.');
    expect(vehiclePhotoErrorMessage(problem(0))).toBe('The upload was interrupted. Check your connection and retry.');
  });

  it('explains every verification failure', () => {
    setAppLanguage('en');
    expect(vehiclePhotoFailureMessage('infected')).toBe("This photo didn't pass the security check. Choose another one.");
    expect(vehiclePhotoFailureMessage('blocked')).toBe("This photo isn't allowed. Choose another one.");
    expect(vehiclePhotoFailureMessage('rejected')).toBe("We couldn't process this photo. Try again.");
    expect(vehiclePhotoFailureMessage('storage_full')).toBe("The photo couldn't be saved. Contact your tax office.");
    expect(vehiclePhotoFailureMessage('timed_out')).toBe('Verifying the photo took too long. Try again.');
    setAppLanguage('es');
    expect(vehiclePhotoFailureMessage('infected')).toBe('Esta foto no pasó la revisión de seguridad. Elige otra.');
  });
});
