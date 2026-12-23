// The words of a policy: the sentence at the top of the page and the
// short digest on the balance card, a branch condition as a tree of
// phrases, one line per timelock, and where each branch stands. Pure
// functions over the core's snapshot, so every wording is tested
// without a widget. The order of the branches and the tone of their
// state are the core's: nothing here sorts or colours.

import 'format.dart';
import 'models.dart';

/// Seconds a block takes on average; the basis of every estimate here,
/// the same as the core's.
const int blockSeconds = 600;

/// Seconds left before a countdown ends, or its block count converted
/// when the core gave no time figure. Null when it gave neither.
int? secondsLeft(Remaining remaining) {
  final seconds = remaining.remainingSeconds;
  if (seconds != null) return seconds;
  final blocks = remaining.remainingBlocks;
  return blocks == null ? null : blocks * blockSeconds;
}

// --- the policy in a sentence -------------------------------------------

/// What the policy says, in one or two sentences: "2 of 3 keys sign.",
/// "Key A signs. A recovery key can spend once a coin has waited about
/// 1 year."
String describePolicy(PolicySnapshot snapshot) {
  switch (snapshot.kind) {
    case PolicyKind.address:
      return 'An address has no policy Gerfaut can read.';
    case PolicyKind.singleKey:
      return 'One key signs. Any coin is spendable now.';
    case PolicyKind.multisig:
      final condition = snapshot.branches.firstOrNull?.condition;
      if (condition is ThreshCondition) {
        if (condition.k == condition.n) return 'All ${condition.n} keys sign.';
        if (condition.k == 1) return 'Any of ${condition.n} keys signs.';
        return '${condition.k} of ${condition.n} keys sign.';
      }
      return 'One key signs. Any coin is spendable now.';
    case PolicyKind.miniscript:
      final primaries = snapshot.branches
          .where((b) => b.role == BranchRole.primary)
          .toList();
      final others = snapshot.branches
          .where((b) => b.role != BranchRole.primary)
          .toList();
      final sentences = <String>[
        if (primaries.isNotEmpty) _primarySentence(primaries, snapshot),
        for (final branch in others) _pathSentence(branch, snapshot),
      ];
      return sentences.join(' ');
  }
}

/// "Key A signs.", "Any 2 of 3 keys sign.", "Key A or Key C signs.",
/// "Key A signs after block 801 432."
String _primarySentence(List<PolicyBranch> branches, PolicySnapshot snapshot) {
  final subjects = <_Subject>[];
  var clause = '';
  for (final branch in branches) {
    final subject = _subjectOf(branch.condition, snapshot);
    if (subject != null) subjects.add(subject);
    // Only the case where every path waits leaves a lock on a primary
    // branch; there is then one primary, and its lock is worth a word.
    if (clause.isEmpty) clause = _lockClause(branch);
  }
  if (subjects.isEmpty) return 'No key signs.';
  final last = subjects.last;
  final text = subjects.map((s) => s.text).join(' or ');
  return '$text ${last.plural ? 'sign' : 'signs'}$clause.';
}

/// "A recovery key can spend once a coin has waited about 1 year.",
/// "Any 2 of 3 emergency keys can spend after block 900 000.", "Another
/// path needs a secret to spend."
String _pathSentence(PolicyBranch branch, PolicySnapshot snapshot) {
  final subject = _pathSubject(branch);
  final clause = _lockClause(branch);
  if (branch.state is NeedsPreimage) {
    return '$subject needs a secret to spend$clause.';
  }
  return '$subject can spend$clause.';
}

/// The keys of a path, named by the path's role: "A recovery key",
/// "Both emergency keys", "Any 2 of 3 recovery keys", "Another path".
String _pathSubject(PolicyBranch branch) {
  final (k, n) = _keyShape(branch.condition);
  final role = switch (branch.role) {
    BranchRole.recovery => 'recovery',
    BranchRole.emergency => 'emergency',
    BranchRole.primary => 'primary',
    BranchRole.other => 'other',
  };
  if (n == 0) return 'Another path';
  if (n == 1) {
    return branch.role == BranchRole.other
        ? 'Another key'
        : '${role == 'emergency' ? 'An' : 'A'} $role key';
  }
  if (k == n) return n == 2 ? 'Both $role keys' : 'All $n $role keys';
  if (k == 1) return 'Any of $n $role keys';
  return 'Any $k of $n $role keys';
}

/// How many keys a branch needs out of how many, read off the keys at
/// the top of its condition: `(1, 1)` for a lone key, `(2, 3)` for a
/// threshold of three keys, `(0, 0)` when no key is involved.
(int, int) _keyShape(PolicyCondition condition) {
  switch (condition) {
    case KeyCondition():
      return (1, 1);
    case ThreshCondition(:final k, :final n, :final items):
      final keys = items.whereType<KeyCondition>().length;
      if (keys == items.length) return (k, n);
      if (k == n) {
        // An "and": the keys sign, the rest are locks or a hash. A
        // nested threshold of keys inside it is the shape that counts.
        for (final item in items) {
          if (item is ThreshCondition) {
            final shape = _keyShape(item);
            if (shape.$2 > 0) return shape;
          }
        }
        return (keys, keys);
      }
      return (k, n);
    case AfterCondition() || OlderCondition() || PreimageCondition():
      return (0, 0);
  }
}

/// " once a coin has waited about 1 year", " after block 801 432",
/// " after Mar 17, 2030 and once a coin has waited about 14 hours".
/// Empty when nothing required holds the branch back.
String _lockClause(PolicyBranch branch) {
  final clauses = <String>[
    for (final lock in branch.timelocks)
      if (lock.required)
        switch (lock.lock) {
          RelativeTimelock(lock: BlocksLock(:final blocks)) =>
            'once a coin has waited ${formatDuration(blocks * blockSeconds)}',
          RelativeTimelock(lock: SecondsLock(:final seconds)) =>
            'once a coin has waited ${formatDuration(seconds)}',
          AbsoluteTimelock(lock: HeightLock(:final height)) =>
            'after block ${groupThousands('$height')}',
          AbsoluteTimelock(lock: TimeLock(:final unix)) =>
            'after ${formatDate(unix)}',
        },
  ];
  return clauses.isEmpty ? '' : ' ${_joinAnd(clauses)}';
}

class _Subject {
  const _Subject(this.text, {required this.plural});

  final String text;
  final bool plural;
}

/// Who signs on a branch: "Key A", "Keys A and B", "Any 2 of 3 keys".
/// Null when the condition names no key.
_Subject? _subjectOf(PolicyCondition condition, PolicySnapshot snapshot) {
  switch (condition) {
    case KeyCondition(:final keyId):
      return _Subject(_keyLabel(keyId, snapshot), plural: false);
    case ThreshCondition(:final k, :final n, :final items):
      final keys = items.whereType<KeyCondition>().toList();
      if (keys.length == items.length) {
        if (k == n) return _keyList(keys, snapshot);
        // One key out of several signs alone: the subject is singular.
        if (k == 1) return _Subject('Any of $n keys', plural: false);
        return _Subject('Any $k of $n keys', plural: true);
      }
      if (k == n) {
        final parts = <_Subject>[
          if (keys.isNotEmpty) _keyList(keys, snapshot),
          for (final item in items)
            if (item is ThreshCondition) ?_subjectOf(item, snapshot),
        ];
        if (parts.isEmpty) return null;
        if (parts.length == 1) return parts.single;
        return _Subject(
          _joinAnd([for (final part in parts) part.text]),
          plural: true,
        );
      }
      return _Subject(
        'Any $k of: ${items.map((i) => _noun(i, snapshot)).join(', ')}',
        plural: true,
      );
    case AfterCondition() || OlderCondition() || PreimageCondition():
      return null;
  }
}

/// "Key A", "Keys A and B", "Keys A, B and C".
_Subject _keyList(List<KeyCondition> keys, PolicySnapshot snapshot) {
  if (keys.length == 1) {
    return _Subject(_keyLabel(keys.single.keyId, snapshot), plural: false);
  }
  final letters = [
    for (final key in keys)
      _keyLabel(key.keyId, snapshot).replaceFirst(RegExp(r'^Key '), ''),
  ];
  return _Subject('Keys ${_joinAnd(letters)}', plural: true);
}

String _keyLabel(String keyId, PolicySnapshot snapshot) =>
    snapshot.keyById(keyId)?.label ?? keyId;

/// "a", "a and b", "a, b and c".
String _joinAnd(List<String> items) {
  if (items.isEmpty) return '';
  if (items.length == 1) return items.single;
  final head = items.sublist(0, items.length - 1).join(', ');
  return '$head and ${items.last}';
}

// --- the digest on the balance card -------------------------------------

/// The policy in a few words for the balance card: "Single key", "2 of
/// 3 keys", "Recovery in about 142 days".
String policyDigest(PolicySnapshot snapshot) {
  switch (snapshot.kind) {
    case PolicyKind.address:
      return 'Watched address';
    case PolicyKind.singleKey:
      return 'Single key';
    case PolicyKind.multisig:
      final condition = snapshot.branches.firstOrNull?.condition;
      if (condition is ThreshCondition) {
        if (condition.k == 1) return 'Any of ${condition.n} keys';
        return '${condition.k} of ${condition.n} keys';
      }
      return 'Single key';
    case PolicyKind.miniscript:
      final branch = digestBranch(snapshot);
      if (branch == null) return 'No spending path';
      final name = _digestName(branch);
      return switch (branch.state) {
        SpendableNow() =>
          '$name ${branch.role == BranchRole.primary ? 'now' : 'open'}',
        LockedBranch(:final until) => _lockedDigest(name, branch, until),
        PerCoinBranch(
          :final next,
          :final unlocked,
          :final waiting,
          :final locked,
        ) =>
          next != null
              ? _inDuration(name, next)
              : unlocked > 0
              ? '$name ${branch.role == BranchRole.primary ? 'now' : 'open'}'
              : waiting > 0
              ? '$name waiting for a block'
              : branch.role != BranchRole.primary
              ? name
              // "Spendable" alone would say coins can move: only an
              // unlocked one says that.
              : locked > 0
              ? '$name locked'
              : 'No coins yet',
        NoCoinsBranch() => switch (_lockDuration(branch)) {
          final int seconds => '$name after ${formatDuration(seconds)}',
          null => 'No coins yet',
        },
        NeedsPreimage() => 'Needs a secret',
      };
  }
}

/// The branch the digest speaks of: the nearest timelocked path, the
/// one the card is asked about, or failing one the primary path, which
/// then says where it stands itself. Null for a policy that is not
/// miniscript, or that has no branch.
PolicyBranch? digestBranch(PolicySnapshot snapshot) {
  if (snapshot.kind != PolicyKind.miniscript) return null;
  final branches = snapshot.branches;
  return branches.where((b) => b.role == BranchRole.recovery).firstOrNull ??
      branches.where((b) => b.role != BranchRole.primary).firstOrNull ??
      branches.firstOrNull;
}

/// The word the digest opens with: "Spendable", "Recovery", or the
/// label of a path with no role of its own.
String _digestName(PolicyBranch branch) => switch (branch.role) {
  BranchRole.primary => 'Spendable',
  BranchRole.recovery => 'Recovery',
  BranchRole.emergency => 'Emergency',
  BranchRole.other => branch.label,
};

/// Where one coin stands on the branch the digest speaks of, in the
/// digest's own words.
class CoinDelay {
  const CoinDelay({required this.text, required this.tone, required this.open});

  /// "Recovery in about 142 days", "Recovery open", "Spendable now".
  final String text;

  /// The core's tone for this coin, never worked out here.
  final BranchTone tone;

  /// Whether the branch can spend the coin now: the one state a check
  /// stands for rather than a clock.
  final bool open;
}

/// Where the coin [outpoint] (`txid:vout`) stands on the branch the
/// digest speaks of, so that its row and the balance card say one
/// thing; null when there is no such branch or it reads no standing for
/// this coin (no timelock, a hash to reveal, a coin it does not know).
CoinDelay? coinDelay(PolicySnapshot snapshot, String outpoint) {
  final branch = digestBranch(snapshot);
  // A primary path open now is all the digest says of a wallet with no
  // later path: every coin stands there, nothing to add on a row.
  if (branch == null ||
      (branch.role == BranchRole.primary && branch.state is SpendableNow)) {
    return null;
  }
  final coin = branch.coin(outpoint);
  if (coin == null) return null;
  final name = _digestName(branch);
  final text = switch (coin.state) {
    UnlockedCoin() =>
      '$name ${branch.role == BranchRole.primary ? 'now' : 'open'}',
    LockedCoin(:final until) => _lockedDigest(name, branch, until),
    // The count starts once the coin is in a block: the whole lock is
    // still ahead of it, as on a wallet with no coin yet. Unless an
    // absolute lock the branch needs still stands, which may keep the
    // coin longer by a span the core does not give.
    WaitingCoin() => switch (_absoluteAhead(branch)
        ? null
        : _lockDuration(branch)) {
      final int seconds => '$name after ${formatDuration(seconds)}',
      null => '$name waiting for a block',
    },
  };
  return CoinDelay(
    text: text,
    tone: coin.tone,
    open: coin.state is UnlockedCoin,
  );
}

/// "Recovery in about 142 days", or "Recovery locked" when the nearest
/// coin's count is unknown: that it waits is known, for how long is not.
String _inDuration(String name, Remaining remaining) {
  final seconds = secondsLeft(remaining);
  if (seconds == null) return '$name locked';
  return '$name in ${formatDuration(seconds)}';
}

/// "Spendable in about 10 days", or "Spendable after block 900 000"
/// when nothing counts down: a wallet that has never synced knows the
/// lock stands, not how far off it is.
String _lockedDigest(String name, PolicyBranch branch, Remaining until) {
  final seconds = secondsLeft(until);
  if (seconds != null) return '$name in ${formatDuration(seconds)}';
  final lock = _absoluteLockText(branch);
  return lock == null ? '$name locked' : '$name after $lock';
}

/// "block 900 000" or "Mar 17, 2030": the first required absolute lock
/// of a branch, in words; null when it has none.
String? _absoluteLockText(PolicyBranch branch) {
  for (final lock in branch.timelocks) {
    if (!lock.required) continue;
    switch (lock.lock) {
      case AbsoluteTimelock(lock: HeightLock(:final height)):
        return 'block ${groupThousands('$height')}';
      case AbsoluteTimelock(lock: TimeLock(:final unix)):
        return formatDate(unix);
      case RelativeTimelock():
        continue;
    }
  }
  return null;
}

/// Whether a required absolute lock of the branch still stands.
bool _absoluteAhead(PolicyBranch branch) => branch.timelocks.any(
  (lock) =>
      lock.required &&
      lock.lock is AbsoluteTimelock &&
      lock.state is! UnlockedLock,
);

/// The full duration of the first required relative lock of a branch,
/// in seconds; null when it has none.
int? _lockDuration(PolicyBranch branch) {
  for (final lock in branch.timelocks) {
    if (!lock.required) continue;
    switch (lock.lock) {
      case RelativeTimelock(lock: BlocksLock(:final blocks)):
        return blocks * blockSeconds;
      case RelativeTimelock(lock: SecondsLock(:final seconds)):
        return seconds;
      case AbsoluteTimelock():
        continue;
    }
  }
  return null;
}

// --- conditions ---------------------------------------------------------

/// A condition as a phrase, with the parts of a nested threshold as
/// its own lines, one level in.
class ConditionLine {
  const ConditionLine(this.text, {this.children = const []});

  final String text;
  final List<ConditionLine> children;
}

/// The condition of a branch in words: "Any 2 of Key A, Key B, Key C",
/// "Key B and a coin having waited 52 560 blocks". A threshold holding
/// another threshold becomes a heading, "Any 2 of:", over one line per
/// part.
ConditionLine describeCondition(
  PolicyCondition condition,
  PolicySnapshot snapshot,
) {
  if (condition is! ThreshCondition) {
    return ConditionLine(_noun(condition, snapshot));
  }
  final ThreshCondition(:k, :n, :items) = condition;
  final nested = items.any((item) => item is ThreshCondition);
  if (nested) {
    return ConditionLine(
      k == n
          ? 'All of:'
          : k == 1
          ? 'Any of:'
          : 'Any $k of:',
      children: [for (final item in items) describeCondition(item, snapshot)],
    );
  }
  final nouns = [for (final item in items) _noun(item, snapshot)];
  if (k == n) return ConditionLine(_joinAnd(nouns));
  if (k == 1) return ConditionLine('Any of ${nouns.join(', ')}');
  return ConditionLine('Any $k of ${nouns.join(', ')}');
}

/// A condition as a noun phrase, for use inside a list.
String _noun(PolicyCondition condition, PolicySnapshot snapshot) {
  return switch (condition) {
    KeyCondition(:final keyId) => _keyLabel(keyId, snapshot),
    ThreshCondition() => describeCondition(condition, snapshot).text,
    PreimageCondition(:final hash) => 'the preimage of a $hash hash',
    AfterCondition(lock: HeightLock(:final height)) =>
      'block ${groupThousands('$height')} reached',
    AfterCondition(lock: TimeLock(:final unix)) =>
      '${formatDate(unix)} reached',
    OlderCondition(lock: BlocksLock(:final blocks)) =>
      'a coin having waited ${formatBlocks(blocks)}',
    OlderCondition(lock: SecondsLock(:final seconds)) =>
      'a coin having waited ${formatDuration(seconds)}',
  };
}

// --- timelocks ----------------------------------------------------------

/// One timelock on one line: "52 560 blocks after the coin arrives ≈
/// 1 year", "block 801 432 ≈ in 10 days", "after Mar 17, 2030". A lock
/// the branch can do without ends in "(optional)". The "≈" is the
/// hedge: an estimate said as "about" behind it would be hedged twice.
String describeTimelock(PolicyTimelock timelock) {
  final text = switch (timelock.lock) {
    RelativeTimelock(lock: BlocksLock(:final blocks)) =>
      '${formatBlocks(blocks)} after the coin arrives '
          '≈ ${formatDuration(blocks * blockSeconds, hedge: false)}',
    RelativeTimelock(lock: SecondsLock(:final seconds)) =>
      '${formatDuration(seconds)} after the coin arrives',
    AbsoluteTimelock(lock: HeightLock(:final height)) => _absolute(
      'block ${groupThousands('$height')}',
      timelock.state,
    ),
    AbsoluteTimelock(lock: TimeLock(:final unix)) => _absolute(
      'after ${formatDate(unix)}',
      timelock.state,
    ),
  };
  return timelock.required ? text : '$text (optional)';
}

/// An absolute lock with where the chain stands against it.
String _absolute(String lock, LockState state) {
  switch (state) {
    case UnlockedLock():
      return '$lock · passed';
    case LockedLock(:final remaining):
      final seconds = secondsLeft(remaining);
      if (seconds == null) return lock;
      return '$lock ≈ in ${formatDuration(seconds, hedge: false)}';
    case PerCoinLock() || NoCoinsLock():
      return lock;
  }
}

// --- branch state -------------------------------------------------------

/// How a branch's pill looks: the core's tone, and for a neutral one
/// the glyph its state calls for.
enum StateTone {
  /// Spendable now: the core's confirmed.
  open,

  /// Opens within the threshold of the timelock alerts: the core's
  /// pending.
  soon,

  /// Locked, further off than that, or for a time nobody knows yet.
  far,

  /// Nothing to count from: no coin, or a coin still in the mempool.
  idle,

  /// A hash preimage is needed; nothing here can say whether it is at
  /// hand.
  secret,
}

/// The look of a branch's pill: the colour the core gave it, and for a
/// neutral one, whether it waits for a time, for a coin, or for a secret.
StateTone _lookOf(PolicyBranch branch) => switch (branch.tone) {
  BranchTone.confirmed => StateTone.open,
  BranchTone.pending => StateTone.soon,
  BranchTone.neutral => switch (branch.state) {
    NoCoinsBranch() || PerCoinBranch(next: null) => StateTone.idle,
    NeedsPreimage() => StateTone.secret,
    _ => StateTone.far,
  },
};

/// Where a branch stands, worded for its pill.
class BranchStatus {
  const BranchStatus(
    this.tone,
    this.label, {
    this.date,
    this.progress,
    this.nextCoin,
    this.waiting,
  });

  final StateTone tone;

  /// "Spendable now", "In 1 432 blocks ≈ 10 days", "3 of 5 coins
  /// unlocked", "No coins yet".
  final String label;

  /// What the coin that opens first has left, under a relative lock:
  /// "1 432 blocks ≈ 10 days", or that it is not known yet.
  final String? nextCoin;

  /// The coins whose lock has run out and that the next block opens:
  /// "2 waiting for a block". Null when there is none.
  final String? waiting;

  /// The estimated day the countdown ends, when there is one.
  final String? date;

  /// How far along the nearest coin's wait is, 0 to 1, for a relative
  /// lock with a coin to count from.
  final double? progress;
}

/// The state of a branch as its pill says it.
BranchStatus describeBranchState(PolicyBranch branch) {
  final tone = _lookOf(branch);
  switch (branch.state) {
    case SpendableNow():
      return BranchStatus(tone, 'Spendable now');
    case NoCoinsBranch():
      return BranchStatus(tone, 'No coins yet');
    case NeedsPreimage():
      return BranchStatus(tone, 'Needs a secret');
    case LockedBranch(:final until):
      // A wallet that never synced has no tip to count from: the lock
      // stands, for a time nobody knows yet.
      if (!_known(until)) return BranchStatus(tone, 'Locked');
      return BranchStatus(
        tone,
        'In ${remainingWords(until)}',
        date: _dateOf(until),
      );
    case PerCoinBranch(
      :final unlocked,
      :final waiting,
      :final next,
      :final total,
    ):
      // Counted the same way whatever the number of coins, one
      // included, as the desktop app counts them. The pill keeps to the
      // count: how long the next coin waits is the "Next coin" line's
      // to say, and the coins a block away have a line of their own.
      // Before the first sync there is no tip to count the next coin
      // from: that it waits is known, for how long is not yet, and the
      // line says when it will be.
      final counted = next != null && _known(next);
      return BranchStatus(
        tone,
        '${groupThousands('$unlocked')} of ${groupThousands('$total')} '
        '${total == 1 ? 'coin' : 'coins'} unlocked',
        date: next == null ? null : _dateOf(next),
        progress: next == null ? null : _progress(branch, next),
        nextCoin: next == null
            ? null
            : counted
            ? remainingWords(next)
            : nextCoinUnknownWords,
        waiting: waiting > 0
            ? '${groupThousands('$waiting')} waiting for a block'
            : null,
      );
  }
}

/// What the "Next coin" line says of a coin that has no count yet.
const String nextCoinUnknownWords = 'known after the first sync';

/// Whether any figure of a countdown is known.
bool _known(Remaining remaining) =>
    remaining.remainingBlocks != null ||
    remaining.remainingSeconds != null ||
    remaining.unlocksAtUnix != null;

/// "1 432 blocks ≈ 10 days" when the figure is in blocks, "10 days"
/// when it is in time alone. The "≈" is the hedge, and an estimate
/// without one goes bare too, as on the desktop.
String remainingWords(Remaining remaining) {
  final seconds = remaining.remainingSeconds;
  final time = seconds == null ? null : formatDuration(seconds, hedge: false);
  final blocks = remaining.remainingBlocks;
  if (blocks != null) {
    return time == null
        ? formatBlocks(blocks)
        : '${formatBlocks(blocks)} ≈ $time';
  }
  return time ?? 'an unknown time';
}

String? _dateOf(Remaining remaining) {
  final at = remaining.unlocksAtUnix;
  return at == null ? null : formatDate(at);
}

/// (total − remaining) / total of the nearest coin against the branch's
/// first required relative lock; null without one.
double? _progress(PolicyBranch branch, Remaining next) {
  for (final lock in branch.timelocks) {
    if (!lock.required) continue;
    final (int total, int? left) = switch (lock.lock) {
      RelativeTimelock(lock: BlocksLock(:final blocks)) => (
        blocks,
        next.remainingBlocks ?? _blocksOf(next.remainingSeconds),
      ),
      RelativeTimelock(lock: SecondsLock(:final seconds)) => (
        seconds,
        next.remainingSeconds,
      ),
      AbsoluteTimelock() => (0, null),
    };
    if (total <= 0 || left == null) continue;
    return ((total - left) / total).clamp(0.0, 1.0);
  }
  return null;
}

int? _blocksOf(int? seconds) =>
    seconds == null ? null : seconds ~/ blockSeconds;
