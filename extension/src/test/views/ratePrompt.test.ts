/**
 * Rating toast: its links, and the in-flight guard that stops a second scan
 * from stacking another toast on top of one still waiting for an answer.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';
import * as sinon from 'sinon';
import * as vscode from 'vscode';

import { ISSUES_URL, MARKETPLACE_LISTING_URL, maybePromptForRating } from '../../ratePrompt';
import { resetMocks } from '../vibrancy/vscode-mock';
import { MockMemento } from '../vibrancy/vscode-mock-classes';

/** Context whose scan counter starts fresh, as on a new install. */
function makeContext(): vscode.ExtensionContext {
  return { globalState: new MockMemento() } as unknown as vscode.ExtensionContext;
}

/** Lets pending promise continuations run up to the open toast. */
function settle(): Promise<void> {
  return new Promise((resolve) => setImmediate(resolve));
}

describe('rate prompt', () => {
  let toast: sinon.SinonStub;
  /** Answers the open toast; the real one stays pending until the user acts. */
  let close: () => void;

  beforeEach(() => {
    resetMocks();
    toast = sinon.stub(vscode.window, 'showInformationMessage').callsFake(
      () =>
        new Promise<undefined>((resolve) => {
          close = () => resolve(undefined);
        }),
    );
  });

  afterEach(() => sinon.restore());

  it('links the store page and the issue tracker', async () => {
    const context = makeContext();
    await maybePromptForRating(context); // first scan: below the threshold
    const second = maybePromptForRating(context);
    await settle();

    const message = String(toast.firstCall.args[0]);
    assert.ok(message.includes(`](${MARKETPLACE_LISTING_URL})`), message);
    assert.ok(message.includes(`](${ISSUES_URL})`), message);
    close();
    await second;
  });

  it('does not open a second toast while one is open', async () => {
    const context = makeContext();
    await maybePromptForRating(context);
    const open = maybePromptForRating(context);
    await settle();

    await maybePromptForRating(context);
    assert.strictEqual(toast.callCount, 1);
    close();
    await open;
  });

  it('releases the guard when showing the toast fails', async () => {
    const context = makeContext();
    await maybePromptForRating(context);
    toast.onFirstCall().rejects(new Error('boom'));
    await assert.rejects(maybePromptForRating(context), /boom/);

    const again = maybePromptForRating(context);
    await settle();
    assert.strictEqual(toast.callCount, 2);
    close();
    await again;
  });
});
