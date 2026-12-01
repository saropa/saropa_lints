/// Pins the hand-written SHA-256 to the published FIPS 180-4 / NIST test
/// vectors, since staleness (plan 4.5) compares these digests across runs
/// and against other tools.
library;

import 'dart:convert';

import 'package:saropa_lints/src/package_api/usage/sha256.dart';
import 'package:test/test.dart';

void main() {
  // Descriptions state WHAT is hashed and the EXPECTED result, per the
  // require_test_description_convention rule.
  test('sha256Hex of empty input returns the known NIST digest', () {
    expect(
      sha256Hex(const []),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
  });

  test('sha256Hex of "abc" (one block) returns the known NIST digest', () {
    expect(
      sha256Hex(utf8.encode('abc')),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  test('sha256Hex of a 448-bit message (padding spills into a second block) '
      'returns the known NIST digest', () {
    expect(
      sha256Hex(
        utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
      ),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    );
  });

  test('sha256Hex of one million "a" (many blocks) returns the known NIST '
      'digest', () {
    expect(
      sha256Hex(List<int>.filled(1000000, 0x61)),
      'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
    );
  });
}
