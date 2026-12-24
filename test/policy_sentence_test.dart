// The sentence of a path no count of keys says right. The desktop app
// reads the same snapshots to the same sentences, in
// `src/lib/policy.test.ts`: a case added here is added there.

import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/policy_text.dart';

const int _year = 52560;
const int _month = 4320;
const int _tip = 200000;
const int _now = 1755000000;

const _a = KeyCondition(keyId: 'k0');
const _b = KeyCondition(keyId: 'k1');
const _c = KeyCondition(keyId: 'k2');
const _d = KeyCondition(keyId: 'k3');
const _e = KeyCondition(keyId: 'k4');
const _f = KeyCondition(keyId: 'k5');

PolicyCondition _thresh(int k, List<PolicyCondition> items) =>
    ThreshCondition(k: k, n: items.length, items: items);

PolicyCondition _and(List<PolicyCondition> items) =>
    _thresh(items.length, items);

PolicyCondition _older(int blocks) =>
    OlderCondition(lock: BlocksLock(blocks: blocks));

const _height = HeightLock(height: _tip + _month);
const _after = AfterCondition(lock: _height);
const _secret = PreimageCondition(hash: 'sha256');

const _monthLeft = Remaining(
  remainingBlocks: _month,
  remainingSeconds: _month * 600,
  unlocksAtUnix: _now + _month * 600,
);

PolicyTimelock _noCoins(int blocks) => PolicyTimelock(
  lock: RelativeTimelock(lock: BlocksLock(blocks: blocks)),
  required: true,
  state: NoCoinsLock(blocks: blocks, seconds: null),
);

const _ahead = PolicyTimelock(
  lock: AbsoluteTimelock(lock: _height),
  required: true,
  state: LockedLock(remaining: _monthLeft),
);

const _passed = PolicyTimelock(
  lock: AbsoluteTimelock(lock: _height),
  required: true,
  state: UnlockedLock(),
);

PolicyBranch _branch(
  BranchRole role,
  PolicyCondition condition, {
  List<PolicyTimelock> timelocks = const [],
  BranchState state = const SpendableNow(),
}) => PolicyBranch(
  id: 'b',
  role: role,
  label: 'Recovery',
  summary: '',
  condition: condition,
  timelocks: timelocks,
  state: state,
  spendableNow: state is SpendableNow,
  tone: state is SpendableNow ? BranchTone.confirmed : BranchTone.neutral,
);

PolicySnapshot _snapshot(List<PolicyBranch> branches) => PolicySnapshot(
  kind: PolicyKind.miniscript,
  script: ScriptKind.witnessScript,
  descriptor: 'wsh(...)',
  policy: '',
  keys: [
    for (final (index, letter) in ['A', 'B', 'C', 'D', 'E', 'F'].indexed)
      PolicyKey(
        id: 'k$index',
        label: 'Key $letter',
        fingerprint: null,
        originPath: null,
        keyShort: 'xpub$letter…',
      ),
  ],
  branches: branches,
  tipHeight: _tip,
  computedAt: _now,
  timeBasis: TimeBasis.wallClock,
  coins: 0,
  hasTimelocks: true,
);

/// Key A any time, and a second path.
PolicySnapshot _path(
  PolicyCondition condition,
  List<PolicyTimelock> timelocks, {
  BranchState state = const NoCoinsBranch(),
  BranchRole role = BranchRole.recovery,
}) => _snapshot([
  _branch(BranchRole.primary, _a),
  _branch(role, condition, timelocks: timelocks, state: state),
]);

void main() {
  test('names a key a threshold is not enough without', () {
    expect(
      describePolicy(
        _path(
          _and([
            _b,
            _thresh(2, [_c, _d, _e]),
            _older(_year),
          ]),
          [_noCoins(_year)],
        ),
      ),
      'Key A signs. Key B and (any 2 of Key C, Key D, Key E) can spend once '
      'a coin has waited about 1 year.',
    );
    expect(
      describePolicy(
        _path(
          _and([
            _b,
            _thresh(1, [_c, _d]),
            _older(_year),
          ]),
          [_noCoins(_year)],
        ),
      ),
      'Key A signs. Key B and (Key C or Key D) can spend once a coin has '
      'waited about 1 year.',
    );
  });

  test('names both of two thresholds', () {
    final both = _and([
      _thresh(2, [_b, _c, _d]),
      _thresh(1, [_e, _f]),
      _older(_year),
    ]);
    expect(
      describePolicy(_path(both, [_noCoins(_year)])),
      'Key A signs. (any 2 of Key B, Key C, Key D) and (Key E or Key F) can '
      'spend once a coin has waited about 1 year.',
    );
  });

  test('names a threshold further down', () {
    final deep = _and([
      _thresh(1, [
        _b,
        _and([
          _c,
          _thresh(1, [_d, _e]),
        ]),
      ]),
      _older(_year),
    ]);
    expect(
      describePolicy(_path(deep, [_noCoins(_year)])),
      'Key A signs. Key B or (Key C and (Key D or Key E)) can spend once a '
      'coin has waited about 1 year.',
    );
  });

  test('spells the everyday path out too', () {
    final wallet = _snapshot([
      _branch(
        BranchRole.primary,
        _and([
          _a,
          _thresh(1, [_b, _c]),
        ]),
      ),
      _branch(BranchRole.primary, _d),
    ]);
    expect(
      describePolicy(wallet),
      'Key A and (Key B or Key C) can spend. Key D signs.',
    );
  });

  test('names a mixed threshold by its members', () {
    // The lock is one way among others to meet it: no part of the tail.
    const lock = PolicyTimelock(
      lock: RelativeTimelock(lock: BlocksLock(blocks: 100)),
      required: false,
      state: NoCoinsLock(blocks: 100, seconds: null),
    );
    final wallet = _snapshot([
      _branch(
        BranchRole.primary,
        _thresh(2, [_a, _b, _older(100)]),
        timelocks: const [lock],
      ),
    ]);
    expect(
      describePolicy(wallet),
      'Any 2 of Key A, Key B, a wait of 100 blocks can spend.',
    );
  });

  test('dates an absolute lock, and says when it has passed', () {
    final condition = _and([
      _b,
      _thresh(1, [_c, _d]),
      _after,
    ]);
    expect(
      describePolicy(
        _path(condition, const [
          _ahead,
        ], state: const LockedBranch(until: _monthLeft)),
      ),
      'Key A signs. Key B and (Key C or Key D) can spend after block '
      '204\u00A0320, about 30 days from now.',
    );
    expect(
      describePolicy(
        _path(condition, const [_passed], state: const SpendableNow()),
      ),
      'Key A signs. Key B and (Key C or Key D) can spend now that block '
      '204\u00A0320 has passed.',
    );
  });

  group('either of two locks', () {
    final either = _and([
      _b,
      _thresh(1, [_older(_year), _after]),
    ]);

    test('is said as a choice, open or not', () {
      // One key is asked for: a lock is never counted as one.
      const sentence =
          'Key A signs. Key B and (a wait of 52\u00A0560 blocks or block '
          '204\u00A0320 or later) can spend.';
      expect(
        describePolicy(_path(either, [_noCoins(_year), _ahead])),
        sentence,
      );
      expect(
        describePolicy(
          _path(either, [
            _noCoins(_year),
            _passed,
          ], state: const SpendableNow()),
        ),
        sentence,
      );
    });

    test('stays apart from the lock every coin waits for', () {
      final mixed = _and([
        _b,
        _thresh(1, [_older(_year), _after]),
        _older(_month),
      ]);
      expect(
        describePolicy(
          _path(mixed, [_noCoins(_year), _ahead, _noCoins(_month)]),
        ),
        'Key A signs. Key B and (a wait of 52\u00A0560 blocks or block '
        '204\u00A0320 or later) can spend once a coin has waited about 30 '
        'days.',
      );
    });

    test('measures no wait the other can cut short', () {
      // Nothing says which of the two a coin will wait for.
      final empty = _path(either, [_noCoins(_year), _ahead]);
      expect(policyDigest(empty), 'Recovery locked');

      // A coin 100 blocks old, a month from the height: what is left is
      // the height's, and no share of the year.
      final counted = _path(
        either,
        [_noCoins(_year), _ahead],
        state: const PerCoinBranch(
          unlocked: 0,
          waiting: 0,
          locked: 1,
          next: _monthLeft,
        ),
      );
      final status = describeBranchState(counted.branches[1]);
      expect(status.nextCoin, '4\u00A0320 blocks ≈ 30 days');
      expect(status.progress, isNull);
      expect(policyDigest(counted), 'Recovery in about 30 days');
    });

    test('names neither of two blocks before the first sync', () {
      const unknown = Remaining(
        remainingBlocks: null,
        remainingSeconds: null,
        unlocksAtUnix: null,
      );
      PolicyTimelock locked(int height) => PolicyTimelock(
        lock: AbsoluteTimelock(lock: HeightLock(height: height)),
        required: true,
        state: const LockedLock(remaining: unknown),
      );
      final wallet = _path(
        _and([
          _b,
          _thresh(1, const [
            AfterCondition(lock: HeightLock(height: 900000)),
            AfterCondition(lock: HeightLock(height: 950000)),
          ]),
        ]),
        [locked(900000), locked(950000)],
        state: const LockedBranch(until: unknown),
      );
      expect(policyDigest(wallet), 'Recovery locked');
    });
  });

  test('names who can spend with a secret, and a path with no key', () {
    expect(
      describePolicy(
        _path(
          _and([_b, _secret]),
          const [],
          state: const NeedsPreimage(),
          role: BranchRole.other,
        ),
      ),
      'Key A signs. Key B can spend with the secret behind a sha256 hash.',
    );
    expect(
      describePolicy(
        _path(
          _and([_secret, _older(_year)]),
          [_noCoins(_year)],
          state: const NeedsPreimage(),
          role: BranchRole.other,
        ),
      ),
      'Key A signs. Anyone can spend once a coin has waited about 1 year and '
      'with the secret behind a sha256 hash.',
    );
  });
}
