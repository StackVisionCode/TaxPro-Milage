import { SessionVault, readMovingSession } from './secure-session-store';

describe('readMovingSession', () => {
  function vault(initial: string | null, failing = false) {
    const state = { value: initial };
    const store: SessionVault = {
      read: async () => {
        if (failing) throw new Error('locked');
        return state.value;
      },
      write: async (value) => {
        if (failing) throw new Error('locked');
        state.value = value;
      },
      remove: async () => {
        state.value = null;
      },
    };
    return { state, store };
  }

  it('reads the new vault without touching the previous one', async () => {
    const previous = vault('old');
    expect(await readMovingSession(vault('new').store, previous.store)).toBe('new');
    expect(previous.state.value).toBe('old');
  });

  it('moves the session an older version left behind', async () => {
    const current = vault(null);
    const previous = vault('old');
    expect(await readMovingSession(current.store, previous.store)).toBe('old');
    expect(current.state.value).toBe('old');
    expect(previous.state.value).toBeNull();
  });

  it('keeps the previous copy when the new vault cannot save it', async () => {
    const previous = vault('old');
    expect(await readMovingSession(vault(null, true).store, previous.store)).toBe('old');
    expect(previous.state.value).toBe('old');
  });

  it('returns no session when the previous vault is locked', async () => {
    expect(await readMovingSession(vault(null).store, vault('old', true).store)).toBeNull();
  });
});
