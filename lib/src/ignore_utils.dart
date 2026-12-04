// ignore_for_file: always_specify_types

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/source/line_info.dart';

import 'ignore_alias_registry.dart';
import 'scan/ignore_directive_parser.dart' show saropaIgnorePrefix;

/// Utilities for handling ignore comments with hyphen/underscore flexibility.
///
/// Dart lint rules conventionally use underscores (e.g., `avoid_print`),
/// but users sometimes write ignore comments with hyphens (e.g., `avoid-print`).
/// This utility allows rules to accept both formats.
///
/// ## Supported Comment Positions
///
/// This utility detects ignore comments in several positions:
///
/// ### Leading comments (above the node)
/// ```dart
/// // ignore: my_rule
/// doSomething();
/// ```
///
/// ### Trailing comments (same line)
/// ```dart
/// doSomething(); // ignore: my_rule
/// ```
///
/// ### Nested expressions (comment on parent)
/// ```dart
/// // ignore: no_empty_block
/// stream.listen((_) {});
/// ```
///
/// ### Constructor arguments
/// ```dart
/// WebsiteItem(
///   url: 'http://example.com', // ignore: require_https
///   label: 'Test',
/// );
/// ```
///
/// ### List/Map items
/// ```dart
/// final urls = [
///   'http://example.com', // ignore: require_https
///   'https://safe.com',
/// ];
/// ```
///
/// ### Chained method calls (mid-chain comments)
/// ```dart
/// position = await Geolocator
///     // ignore: require_android_permission_request
///     .getCurrentPosition();
/// ```
///
/// ## Implementation Notes
///
/// Trailing comments are stored as `precedingComments` on subsequent tokens,
/// not on the current token. This utility walks forward through tokens to find
/// trailing comments, using line information to ensure the comment is actually
/// on the same line as the target node.
class IgnoreUtils {
  IgnoreUtils._();

  /// Converts a rule name from underscore format to hyphen format.
  ///
  /// Example: `no_empty_block` -> `no-empty-block`
  /// Returns empty string if [ruleName] is null.
  static String toHyphenated(String? ruleName) =>
      ruleName?.replaceAll('_', '-') ?? '';

  /// Checks if a rule is suppressed at the file level via
  /// `// ignore_for_file:` directive.
  ///
  /// Searches the raw file content for an `ignore_for_file:` comment
  /// containing the given [ruleName] (supports both underscore and hyphen
  /// formats). Returns `true` if the entire file should be skipped.
  ///
  /// This is intentionally a string-based search on file content rather
  /// than an AST walk, for performance — it runs once per rule per file
  /// before any AST callbacks are registered.
  /// Returns false if [fileContent] or [ruleName] is null or empty.
  static bool isIgnoredForFile(String? fileContent, String? ruleName) {
    if (fileContent == null || fileContent.isEmpty) return false;
    if (ruleName == null || ruleName.isEmpty) return false;

    // Fast pre-check avoids regex compilation for the common case
    if (!fileContent.contains('ignore_for_file:')) return false;

    final hyphenatedName = toHyphenated(ruleName);
    if (hyphenatedName.isEmpty) return false;

    // Match the rule name inside an ignore_for_file comment.
    // Uses \b word boundaries to avoid matching substrings
    // (e.g., `avoid_print` must not match `avoid_print_in_production`).
    // The alternation also carries the rule's `saropa_lints/<alias>` forms so
    // a renamed rule stays suppressed by its old, prefixed id.
    final pattern = RegExp(
      r'//\s*ignore_for_file\s*:[^\n]*\b(?:'
      '${_nameAlternation(ruleName, hyphenatedName)}'
      r')\b',
    );
    return pattern.hasMatch(fileContent);
  }

  /// Regex alternation (no group) of every spelling of [ruleName] an ignore
  /// comment may use: the name, its hyphenated form, and `saropa_lints/<alias>`
  /// for each alias the rule honors (see [IgnoreAliasRegistry]).
  ///
  /// Aliases are emitted ONLY with the plugin prefix. An unprefixed alias can
  /// be a Dart SDK or other-plugin lint id, so honoring it would let a comment
  /// aimed at another tool silence this rule. The registry already excludes
  /// aliases that equal a current rule name or are claimed by two rules, so a
  /// current name always wins over an alias.
  static String _nameAlternation(String ruleName, String hyphenatedName) {
    final parts = <String>[
      RegExp.escape(ruleName),
      RegExp.escape(hyphenatedName),
      for (final alias in IgnoreAliasRegistry.aliasesOf(ruleName))
        '${RegExp.escape(saropaIgnorePrefix)}${RegExp.escape(alias)}',
    ];
    return parts.join('|');
  }

  /// Whether an ignore-comment's [text] names [ruleName] (or its hyphenated
  /// form) as a whole word.
  ///
  /// A bare `text.contains(ruleName)` is wrong: `my_rule` is a substring of
  /// `my_rule_extended`, so an `// ignore: my_rule_extended` directive would
  /// wrongly suppress the shorter, distinct `my_rule`. The `\b` boundaries make
  /// this match the same semantics as [isIgnoredForFile] (`_` is a word
  /// character, so `\bmy_rule\b` does not match inside `my_rule_extended`).
  static bool _commentNamesRule(
    String text,
    String ruleName,
    String hyphenatedName,
  ) {
    final RegExp pattern = RegExp(
      r'\b(?:'
      '${_nameAlternation(ruleName, hyphenatedName)}'
      r')\b',
    );
    return pattern.hasMatch(text);
  }

  /// Checks if a token has preceding comments containing an ignore directive
  /// for the given rule name (supports both underscore and hyphen formats).
  static bool hasIgnoreCommentOnToken(Token? token, String ruleName) {
    final String hyphenatedName = toHyphenated(ruleName);
    Token? comment = token?.precedingComments;

    while (comment != null) {
      final String text = comment.lexeme;
      if (text.contains('ignore:')) {
        if (_commentNamesRule(text, ruleName, hyphenatedName)) {
          return true;
        }
      }
      comment = comment.next;
    }
    return false;
  }

  /// Checks for a leading `// ignore:` directive governing a diagnostic that is
  /// reported directly on [token] — typically a declaration's NAME token
  /// (`reporter.atToken(node.nameToken)`).
  ///
  /// A leading `// ignore:` written on the line above a declaration attaches to
  /// the declaration's FIRST token on that line (the `class`/`enum`/`mixin`
  /// keyword), never to the name token sitting mid-line. [hasIgnoreCommentOnToken]
  /// inspects only the name token's own `precedingComments` — always `null` for
  /// a mid-line name token — so the directive is invisible to it, and a
  /// correctly-placed line-level `// ignore:` silently does nothing. See
  /// plans/history/2026.06/2026.06.04/infra_ignore_comment_not_honored_attoken_declaration_name.md.
  ///
  /// This walks back across the tokens that share [token]'s own line to reach
  /// the line-leading token, then reuses [_hasValidLeadingIgnoreComment] so the
  /// placement rules are identical to node-based suppression and the analyzer's
  /// line-based `// ignore:` semantics: the directive must be on the line
  /// immediately above the diagnostic line (and at the start of that line), or
  /// trailing on the same line.
  ///
  /// Keying off [token]'s line (not the enclosing declaration's `node.offset`,
  /// which for a doc-commented declaration points at the `///` line) is what
  /// lets the common `///`-then-`// ignore:`-then-declaration ordering resolve —
  /// the gap the node-path left open (see the doc-comment sibling fix's "Known
  /// remaining gap"). It intentionally does NOT suppress a `// ignore:` placed
  /// above an annotation block, because the diagnostic is reported on the name
  /// line, not the `@` line — matching the analyzer, which suppresses only the
  /// line immediately below the directive.
  ///
  /// Returns `false` when [lineInfo] is `null` (the "line above" relationship is
  /// unknowable without it); callers should fall back to [hasIgnoreCommentOnToken].
  static bool hasLeadingIgnoreCommentBeforeToken(
    Token token,
    String ruleName,
    LineInfo? lineInfo,
  ) {
    if (lineInfo == null) return false;

    final int tokenLine = lineInfo.getLocation(token.offset).lineNumber;

    // Walk back to the first token on the diagnostic token's line. The leading
    // `// ignore:` hangs off that token's `precedingComments`, not the name's.
    // Comments are NOT part of the `.previous` chain (they attach via
    // `precedingComments`), so this only crosses real code tokens and stops at
    // the line boundary or the start of the token stream.
    Token lineLeadingToken = token;
    Token? previous = token.previous;
    while (previous != null &&
        previous.offset >= 0 &&
        lineInfo.getLocation(previous.offset).lineNumber == tokenLine) {
      lineLeadingToken = previous;
      previous = previous.previous;
    }

    return _hasValidLeadingIgnoreComment(
      lineLeadingToken,
      ruleName,
      tokenLine,
      lineInfo,
    );
  }

  /// Checks for ignore comments on the node or any of its ancestors.
  ///
  /// This handles cases where the ignore comment is on a parent expression,
  /// such as when suppressing a lint on a callback within a method chain.
  ///
  /// Also handles trailing ignore comments on the same line.
  ///
  /// Special handling for:
  /// - **MethodInvocation**: checks the `.` operator and method name tokens,
  ///   allowing ignore comments mid-chain:
  ///   ```dart
  ///   object
  ///       // ignore: rule_name
  ///       .method()
  ///   ```
  /// - **PropertyAccess**: similarly checks operator and property tokens
  /// - **CatchClause**: checks the token before the catch clause
  static bool hasIgnoreComment(AstNode node, String ruleName) {
    // Get line info for validation
    final root = node.root;
    LineInfo? lineInfo;
    if (root is CompilationUnit) {
      lineInfo = root.lineInfo;
    }

    final int nodeStartLine =
        lineInfo?.getLocation(node.offset).lineNumber ?? -1;

    // Check the node's own begin token (and, for AnnotatedNodes, the post-doc
    // token — see _nodeHasLeadingIgnore).
    if (_nodeHasLeadingIgnore(node, ruleName, nodeStartLine, lineInfo)) {
      return true;
    }

    // Special case for MethodInvocation: check operator and methodName tokens
    // This handles comments placed mid-chain like:
    //   object
    //       // ignore: rule_name
    //       .method()
    if (node is MethodInvocation) {
      final Token? operator = node.operator;
      if (operator != null) {
        final int operatorLine =
            lineInfo?.getLocation(operator.offset).lineNumber ?? nodeStartLine;
        if (_hasValidLeadingIgnoreComment(
          operator,
          ruleName,
          operatorLine,
          lineInfo,
        )) {
          return true;
        }
      }
      final int methodNameLine =
          lineInfo?.getLocation(node.methodName.offset).lineNumber ??
          nodeStartLine;
      if (_hasValidLeadingIgnoreComment(
        node.methodName.beginToken,
        ruleName,
        methodNameLine,
        lineInfo,
      )) {
        return true;
      }
    }

    // Special case for PropertyAccess: check operator and propertyName tokens
    if (node is PropertyAccess) {
      final int operatorLine =
          lineInfo?.getLocation(node.operator.offset).lineNumber ??
          nodeStartLine;
      if (_hasValidLeadingIgnoreComment(
        node.operator,
        ruleName,
        operatorLine,
        lineInfo,
      )) {
        return true;
      }
      final int propertyLine =
          lineInfo?.getLocation(node.propertyName.offset).lineNumber ??
          nodeStartLine;
      if (_hasValidLeadingIgnoreComment(
        node.propertyName.beginToken,
        ruleName,
        propertyLine,
        lineInfo,
      )) {
        return true;
      }
    }

    // Special case for CatchClause: check the token before the catch clause
    if (node is CatchClause) {
      final Token? prevToken = node.beginToken.previous;
      if (prevToken != null &&
          _hasValidLeadingIgnoreComment(
            prevToken,
            ruleName,
            nodeStartLine,
            lineInfo,
          )) {
        return true;
      }
    }

    // Special case for ConditionalExpression operands (`? then` / `: else`).
    // A standalone `// ignore:` on its own line directly above a ternary branch
    // attaches to the `?`/`:` operator token (a comment hangs off the NEXT
    // token in the stream), never to a token of the flagged operand. The
    // node/parent walk only probes ancestor beginTokens, which for a
    // ConditionalExpression is the condition's first token — far above the
    // comment — so the suppression is otherwise dropped. See
    // plans/history/2026.06/2026.06.14/infra_scan_ignore_comment_mid_ternary_operand_not_honored.md.
    if (_conditionalBranchHasLeadingIgnore(node, ruleName, lineInfo)) {
      return true;
    }

    // Walk up the parent chain to find comments on ancestor expressions.
    //
    // Each ancestor is checked against ITS OWN start line, not the flagged
    // leaf's. A diagnostic reported on a node deep inside a multi-line
    // statement (e.g. `avoid_recursive_calls` flags the inner self-call
    // expression, which can sit several lines below the statement keyword)
    // must still honor a leading `// ignore:` written above the statement.
    // Reusing the leaf's `nodeStartLine` made the `commentLine ==
    // start - 1` guard compare against the wrong line, so the directive
    // silently did nothing whenever the leaf and the enclosing statement
    // were on different lines. See
    // bugs/infra_ignore_directives_not_honored_for_custom_rules.md.
    AstNode? current = node.parent;
    Statement? containingStatement;
    while (current != null) {
      // The reference line for the "comment is immediately above" guard is the
      // ancestor's DECLARATION line, not necessarily `current.offset`. For an
      // AnnotatedNode `current.offset` is the `///` doc-comment token, but the
      // leading `// ignore:` (and the `_nodeHasLeadingIgnore` post-doc probe)
      // sits immediately above `firstTokenAfterCommentAndMetadata` — so the
      // guard must compare against that token's line, or a doc-commented
      // declaration regresses.
      final int referenceOffset = current is AnnotatedNode
          ? current.firstTokenAfterCommentAndMetadata.offset
          : current.offset;
      final int currentStartLine =
          lineInfo?.getLocation(referenceOffset).lineNumber ?? nodeStartLine;
      if (_nodeHasLeadingIgnore(
        current,
        ruleName,
        currentStartLine,
        lineInfo,
      )) {
        return true;
      }

      // Track the containing statement
      if (current is Statement) {
        containingStatement = current;
        break;
      }

      current = current.parent;
    }

    // Check for trailing same-line comments on the node itself
    if (_hasTrailingIgnoreComment(node, ruleName)) return true;

    // IMPORTANT: Also check trailing comments on the containing statement
    // This handles cases like: final x = 'value'; // ignore: rule
    // where the comment is at the end of the statement, not immediately after the value
    if (containingStatement != null) {
      if (_hasTrailingIgnoreComment(containingStatement, ruleName)) {
        return true;
      }
    }

    return false;
  }

  /// Checks for a valid leading `// ignore:` directive on [node], probing every
  /// token its directive could legitimately hang off.
  ///
  /// Two tokens must be inspected for an [AnnotatedNode]:
  /// - [AstNode.beginToken] — the `@` metadata token (or, with no doc comment
  ///   and no metadata, the declaration keyword). A `// ignore:` placed above
  ///   an annotation attaches here, so this MUST still be checked or annotated
  ///   declarations regress.
  /// - [AnnotatedNode.firstTokenAfterCommentAndMetadata] — the declaration
  ///   keyword (e.g. `static`/`final`). When a `///` doc comment is present,
  ///   `beginToken` resolves to the doc-comment token whose own
  ///   `precedingComments` is null, so the `// ignore:` (which then hangs off
  ///   this post-doc token) is invisible to a beginToken-only walk and the
  ///   suppression silently never fires. This is the doc-comment bug fix.
  ///
  /// Both probes share the unchanged `commentLine == nodeStartLine - 1` guard
  /// in [_hasValidLeadingIgnoreComment], so widening the tokens inspected does
  /// not loosen placement (the `///` lines never match — they contain no
  /// `ignore:`).
  static bool _nodeHasLeadingIgnore(
    AstNode node,
    String ruleName,
    int nodeStartLine,
    LineInfo? lineInfo,
  ) {
    if (_hasValidLeadingIgnoreComment(
      node.beginToken,
      ruleName,
      nodeStartLine,
      lineInfo,
    )) {
      return true;
    }
    if (node is AnnotatedNode) {
      final Token postDoc = node.firstTokenAfterCommentAndMetadata;
      if (!identical(postDoc, node.beginToken)) {
        // The leading `// ignore:` sits immediately above the declaration
        // keyword, NOT above the `///` doc comment. For an AnnotatedNode
        // `node.offset` (and thus the caller's `nodeStartLine`) points at the
        // doc-comment token, so the post-doc probe must key off the declaration
        // token's OWN line — otherwise the guard compares the comment against
        // `docLine - 1` and the conventional below-doc placement silently
        // no-ops. Matches the ancestor-walk's `firstTokenAfterCommentAndMetadata`
        // reference line and `hasLeadingIgnoreCommentBeforeToken`. See
        // bugs/infra_ignore_leading_doc_commented_self_node_not_honored.md.
        final int postDocLine =
            lineInfo?.getLocation(postDoc.offset).lineNumber ?? nodeStartLine;
        if (_hasValidLeadingIgnoreComment(
          postDoc,
          ruleName,
          postDocLine,
          lineInfo,
        )) {
          return true;
        }
      }
    }
    return false;
  }

  /// Probes the `?`/`:` operator token of an enclosing [ConditionalExpression]
  /// for a standalone leading `// ignore:` governing the ternary branch that
  /// the flagged [node] begins.
  ///
  /// In Dart's token stream a comment placed on its own line between the
  /// operands of a ternary attaches to the `precedingComments` of the operator
  /// token that follows it — `?` for the then-branch, `:` for the else-branch —
  /// never to a token of the flagged operand. The general node/parent walk in
  /// [hasIgnoreComment] only inspects ancestor `beginToken`s, and a
  /// `ConditionalExpression`'s `beginToken` is the condition's first token, so a
  /// correctly-placed standalone ignore above a branch is otherwise invisible.
  ///
  /// Only fires when [node] begins the branch (after unwrapping surrounding
  /// parentheses), keying the placement guard to the branch operand's own start
  /// line. This keeps placement precise: a comment above the condition, or above
  /// the *other* branch, does not leak onto this one. A `// ignore:` above the
  /// condition is still handled — but by the node/ancestor walk, not here, since
  /// that comment hangs off the condition's own begin token.
  static bool _conditionalBranchHasLeadingIgnore(
    AstNode node,
    String ruleName,
    LineInfo? lineInfo,
  ) {
    if (lineInfo == null) return false;

    // Ascend to the nearest enclosing ConditionalExpression, remembering the
    // direct child of that conditional we arrived through — that child is
    // exactly one of `condition` / `thenExpression` / `elseExpression`. Stop at
    // a Statement boundary (e.g. a closure body) so a ternary further up the
    // tree does not spuriously govern a node nested inside a branch.
    AstNode child = node;
    AstNode? current = node.parent;
    while (current != null && current is! ConditionalExpression) {
      if (current is Statement) return false;
      child = current;
      current = current.parent;
    }
    if (current is! ConditionalExpression) return false;

    // The operator token whose precedingComments would hold a standalone ignore
    // for this branch: `?` precedes the then-expression, `:` the else.
    final Token operatorToken;
    final Expression branch;
    if (identical(current.thenExpression, child)) {
      operatorToken = current.question;
      branch = current.thenExpression;
    } else if (identical(current.elseExpression, child)) {
      operatorToken = current.colon;
      branch = current.elseExpression;
    } else {
      // node is in the condition — handled by the node/ancestor walk instead.
      return false;
    }

    // Require the flagged node to start the branch so the operator-attached
    // comment genuinely governs it (not a later sub-expression on another
    // line). Unwrap parens so `: (flagged)` still resolves: the comment above
    // it hangs off the `:` while the inner node starts after the `(`.
    Expression unwrapped = branch;
    while (unwrapped is ParenthesizedExpression) {
      unwrapped = unwrapped.expression;
    }
    if (node.offset != branch.offset && node.offset != unwrapped.offset) {
      return false;
    }

    final int operandLine = lineInfo.getLocation(branch.offset).lineNumber;
    return _hasValidLeadingIgnoreComment(
      operatorToken,
      ruleName,
      operandLine,
      lineInfo,
    );
  }

  /// Checks if a token has a valid leading ignore comment for a node.
  ///
  /// A comment is a valid leading comment if:
  /// - It contains the ignore directive for the rule
  /// - It's on the same line as the target node's start, OR
  /// - It's on the line immediately before AND appears at the start of that line
  ///   (not as a trailing comment after other code)
  ///
  /// This prevents trailing comments (meant for previous siblings) from
  /// being incorrectly treated as leading comments for subsequent siblings.
  static bool _hasValidLeadingIgnoreComment(
    Token token,
    String ruleName,
    int nodeStartLine,
    LineInfo? lineInfo,
  ) {
    final String hyphenatedName = toHyphenated(ruleName);
    Token? comment = token.precedingComments;

    while (comment != null) {
      final String text = comment.lexeme;
      if (text.contains('ignore:')) {
        if (_commentNamesRule(text, ruleName, hyphenatedName)) {
          // If we have line info, validate the comment is a proper leading comment
          if (lineInfo != null && nodeStartLine > 0) {
            final commentLine = lineInfo.getLocation(comment.offset).lineNumber;

            if (commentLine == nodeStartLine) {
              // Same line as node start - valid leading comment
              return true;
            }

            if (commentLine == nodeStartLine - 1) {
              // Line before node - only valid if comment is at START of line
              // (i.e., it's a standalone comment, not trailing after other code)
              if (_isCommentAtLineStart(comment, token, lineInfo)) {
                return true;
              }
              // Comment is after other code on that line - it's a trailing comment
              // for that other code, not a leading comment for our node
            }
            // Comment is more than 1 line before - not a leading comment
          } else {
            // No line info available, fall back to original behavior
            return true;
          }
        }
      }
      comment = comment.next;
    }
    return false;
  }

  /// Checks if a comment appears at the start of its line (no code before it).
  ///
  /// A comment at the start of a line is likely a leading comment for the next
  /// statement. A comment NOT at the start (i.e., after code) is a trailing
  /// comment for the code before it on that line.
  ///
  /// [comment] is the comment token to check.
  /// [tokenHoldingComment] is the token whose precedingComments contains this
  /// comment (needed to find the previous code token).
  static bool _isCommentAtLineStart(
    Token comment,
    Token tokenHoldingComment,
    LineInfo lineInfo,
  ) {
    final commentLine = lineInfo.getLocation(comment.offset).lineNumber;

    // Check the token immediately before the token holding this comment
    // If that token ends on the same line as the comment, then the comment
    // is a trailing comment for that token, not a leading comment
    final Token? prevToken = tokenHoldingComment.previous;
    // A synthetic start-of-file token has offset -1; `lineInfo.getLocation(-1)`
    // clamps to line 1, which spuriously equals a line-1 comment's line and
    // would mislabel a genuine leading `// ignore:` on the first line as
    // trailing. There is no real code before it, so the comment IS leading.
    // This matters for any declaration at the very top of a file.
    if (prevToken != null && prevToken.offset >= 0) {
      final prevTokenEndLine = lineInfo.getLocation(prevToken.end).lineNumber;
      if (prevTokenEndLine == commentLine) {
        // Previous token ends on the same line as the comment
        // So this is a trailing comment, not a leading comment
        return false;
      }
    }

    return true;
  }

  /// Checks for a trailing ignore comment on the same line as the node.
  ///
  /// Trailing comments are stored as `precedingComments` on subsequent tokens.
  /// We walk forward through tokens, checking each one's precedingComments,
  /// and verify the comment is on the same line as the node's end.
  static bool _hasTrailingIgnoreComment(AstNode node, String ruleName) {
    final String hyphenatedName = toHyphenated(ruleName);

    // Get line info from the compilation unit for line comparisons
    final root = node.root;
    if (root is! CompilationUnit) return false;
    final lineInfo = root.lineInfo;

    // Get the line number of the node's end
    final nodeEndLine = lineInfo.getLocation(node.end).lineNumber;

    // Walk forward through tokens looking for trailing comments on same line.
    //
    // The walk is bounded by the LINE, not by a small token count. A trailing
    // `// ignore:` hangs off the first token after it (usually the first
    // token of the next line), so it is only reachable after every remaining
    // token on the node's line has been passed. The old fixed cap of 10 tokens
    // gave up early whenever the flagged node sat mid-line with more than 10
    // tokens after it, e.g. the downstream
    // `=> c ? DateTime(y, m, d).addDays((n ?? 1) - 1) : null; // ignore: ...`
    // (expression body, so there is no containing Statement to fall back on)
    // and the directive was silently not honored. [_checkTokenCommentsOnLine]
    // stops the walk at the first token past the line; the cap below is only a
    // guard against pathological single-line files (minified/generated code).
    Token? currentToken = node.endToken.next;
    int tokensChecked = 0;
    const maxTokensToCheck = 2000;

    while (currentToken != null && tokensChecked < maxTokensToCheck) {
      // Check this token's precedingComments
      final result = _checkTokenCommentsOnLine(
        currentToken,
        ruleName,
        hyphenatedName,
        nodeEndLine,
        lineInfo,
      );
      if (result == _CommentCheckResult.found) return true;
      if (result == _CommentCheckResult.pastLine) break;

      // The EOF token links to itself, so without this stop a file whose last
      // line holds the node (no trailing newline) would spin until the cap.
      if (currentToken.isEof) break;

      currentToken = currentToken.next;
      tokensChecked++;
    }

    return false;
  }

  /// Checks a token's preceding comments for an ignore directive on the target line.
  ///
  /// Returns:
  /// - [_CommentCheckResult.found] if matching ignore comment found on target line
  /// - [_CommentCheckResult.pastLine] if we've moved past the target line
  /// - [_CommentCheckResult.notFound] otherwise
  static _CommentCheckResult _checkTokenCommentsOnLine(
    Token token,
    String ruleName,
    String hyphenatedName,
    int targetLine,
    LineInfo lineInfo,
  ) {
    // First, check if this token has any comments on the target line
    Token? comment = token.precedingComments;
    while (comment != null) {
      final commentLine = lineInfo.getLocation(comment.offset).lineNumber;

      // Only consider comments on the same line as the node's end
      if (commentLine == targetLine) {
        final String text = comment.lexeme;
        if (text.contains('ignore:')) {
          if (_commentNamesRule(text, ruleName, hyphenatedName)) {
            return _CommentCheckResult.found;
          }
        }
      }

      comment = comment.next;
    }

    // After checking comments, if the token itself is past our target line, stop searching
    // Note: We check this AFTER examining comments because trailing comments on line N
    // are often attached as precedingComments to the first token of line N+1.
    // That first token past line N is the LAST one that can hold a comment on
    // line N (comments attach to the next token in the stream), so the walk
    // ends there. The old `> targetLine + 1` let it keep walking the whole of
    // line N+1, which was harmless only while the token cap was 10; with the
    // line-bounded walk in [_hasTrailingIgnoreComment] it would be wasted work.
    final tokenLine = lineInfo.getLocation(token.offset).lineNumber;
    if (tokenLine > targetLine) {
      return _CommentCheckResult.pastLine;
    }

    return _CommentCheckResult.notFound;
  }
}

/// Result of checking a token's comments for an ignore directive.
enum _CommentCheckResult {
  /// Matching ignore comment found on target line.
  found,

  /// No matching comment found, continue searching.
  notFound,

  /// Moved past the target line, stop searching.
  pastLine,
}
