import { TestBed } from '@angular/core/testing';
import { ActionSheetButton, ActionSheetController } from '@ionic/angular';

import { PasswordChangeRequiredError } from './customer-login-outcome';
import {
  EXTERNAL_BROWSER,
  PasswordChangePromptService,
  passwordChangeSheet,
} from './password-change-prompt.service';
import { portalLoginUrl } from './session-end';
import { SessionEndService } from './session-end.service';

describe('PasswordChangePromptService', () => {
  const portalUrl = 'https://acme.taxoffix.io/portal/client/auth/login';

  describe('sheet copy', () => {
    it('names the office when the portal is known', () => {
      expect(passwordChangeSheet('Acme Tax', portalUrl)).toEqual({
        header: 'Actualiza tu contraseña',
        message:
          "Acme Tax te pide elegir una contraseña nueva. Lo harás en el portal de clientes de Acme Tax; después vuelve e inicia sesión aquí.",
        openLabel: 'Abrir el portal de Acme Tax',
        dismissLabel: 'Ahora no',
      });
    });

    it('uses generic copy without an office portal', () => {
      const sheet = passwordChangeSheet('Acme Tax', null);

      expect(sheet.message).toBe(
        "Tu oficina te pide elegir una contraseña nueva. Lo harás en el portal de clientes de tu oficina; después vuelve e inicia sesión aquí."
      );
      expect(sheet.openLabel).toBe('Abrir el portal de clientes');
    });

    it('uses generic copy without the office name', () => {
      expect(passwordChangeSheet('  ', portalUrl).openLabel).toBe(
        'Abrir el portal de clientes'
      );
    });
  });

  describe('prompt', () => {
    let open: jasmine.Spy;
    let buttons: ActionSheetButton[];
    let header: string | undefined;
    let present: jasmine.Spy;

    beforeEach(() => {
      open = jasmine.createSpy('open').and.resolveTo();
      present = jasmine.createSpy('present').and.resolveTo();
      TestBed.configureTestingModule({
        providers: [
          { provide: EXTERNAL_BROWSER, useValue: { open } },
          {
            provide: ActionSheetController,
            useValue: {
              create: async (options: {
                header?: string;
                buttons: ActionSheetButton[];
              }) => {
                header = options.header;
                buttons = options.buttons;
                return { present };
              },
            },
          },
          {
            provide: SessionEndService,
            useValue: { portalLoginUrl: () => 'https://helper.example/portal' },
          },
        ],
      });
    });

    const press = async (text: string) => {
      const button = buttons.find((b) => b.text === text);
      expect(button).withContext(text).toBeDefined();
      await (button!.handler as () => unknown)();
    };

    it('opens the office portal from the sheet', async () => {
      await TestBed.inject(PasswordChangePromptService).show(
        new PasswordChangeRequiredError(portalUrl),
        'Acme Tax'
      );

      expect(present).toHaveBeenCalled();
      expect(header).toBe('Actualiza tu contraseña');
      await press('Abrir el portal de Acme Tax');
      expect(open).toHaveBeenCalledWith({ url: portalUrl });
    });

    it('opens the central client login when Auth has no portal URL', async () => {
      await TestBed.inject(PasswordChangePromptService).show(
        new PasswordChangeRequiredError(null),
        'Acme Tax'
      );

      await press('Abrir el portal de clientes');
      // Sin `portalUrl` la oficina no tiene subdominio activo: login central.
      expect(open).toHaveBeenCalledWith({ url: portalLoginUrl(null) });
    });

    it('does nothing on "Ahora no"', async () => {
      await TestBed.inject(PasswordChangePromptService).show(
        new PasswordChangeRequiredError(portalUrl),
        'Acme Tax'
      );

      expect(buttons.find((b) => b.text === 'Ahora no')?.role).toBe('cancel');
      expect(open).not.toHaveBeenCalled();
    });
  });
});
