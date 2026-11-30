/**
 * Rating popup: the "shown" flag must be saved before the popup appears, since
 * the popup stays pending until answered and must never be shown twice.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';
import * as sinon from 'sinon';
import * as vscode from 'vscode';

import { maybePromptForRating } from '../../ratePrompt';
import { resetMocks } from '../vibrancy/vscode-mock';
import { MockMemento } from '../vibrancy/vscode-mock-classes';

describe('rate prompt', () => {
  beforeEach(() => resetMocks());
  afterEach(() => sinon.restore());

  it('saves the shown flag before showing the message', async () => {
    const globalState = new MockMemento();
    const context = {
      globalState,
      extension: { packageJSON: { publisher: 'p', name: 'n', displayName: 'N' } },
    } as unknown as vscode.ExtensionContext;
    // Read the flag at the moment the popup is requested, not afterwards.
    let savedWhenShown: boolean | undefined;
    const popup = sinon.stub(vscode.window, 'showInformationMessage').callsFake(async () => {
      savedWhenShown = globalState.get<boolean>('saropaLints.rate.shown');
      return undefined;
    });

    await maybePromptForRating(context);

    assert.strictEqual(popup.callCount, 1);
    assert.strictEqual(savedWhenShown, true);
  });

  it('stays silent when the earlier prompt was left unanswered', async () => {
    // That prompt appeared at the second scan and wrote nothing else until answered.
    const globalState = new MockMemento();
    await globalState.update('saropaLints.rate.scanCount', 2);
    const popup = sinon.stub(vscode.window, 'showInformationMessage');

    await maybePromptForRating({ globalState } as unknown as vscode.ExtensionContext);

    assert.strictEqual(popup.callCount, 0);
  });
});
