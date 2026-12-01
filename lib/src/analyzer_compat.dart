// ignore_for_file: depend_on_referenced_packages -- analyzer is a transitive dep
// ignore_for_file: avoid_dynamic_calls_extended -- dynamic dispatch is the whole point of version-probing shims
// ignore_for_file: avoid_unsafe_cast -- casts follow is-checks or are guarded by catch; safe in context
// ignore_for_file: avoid_catch_all -- bare catches gate version-detection fallbacks, not error handling
// ignore_for_file: require_catch_logging -- silent fallback is intentional: failure means "API missing, try next"
// ignore_for_file: avoid_swallowing_exceptions -- same as above: swallowed = "not this analyzer version"

/// Compatibility shims for analyzer 9-11.
///
/// In analyzer 12, [ClassBody] exposes `.members` directly.
/// In analyzer 11, [ClassBody] is sealed with no `.members` — only
/// [BlockClassBody] has it, while [EmptyClassBody] has none.
///
/// This extension bridges the gap so rule code can continue using
/// `node.body.members` unchanged.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/error/error.dart';

/// Provides `.members` on [ClassBody] for analyzer 11 compatibility.
///
/// In analyzer 12 this getter is native on [ClassBody].
/// In analyzer 11 only [BlockClassBody] has it; [EmptyClassBody] has no
/// members. This extension returns an empty list for [EmptyClassBody].
extension ClassBodyMembersCompat on ClassBody {
  /// The members declared in the class body.
  ///
  /// Returns the real member list for [BlockClassBody], or an empty
  /// unmodifiable list for [EmptyClassBody].
  List<ClassMember> get members {
    final self = this;
    if (self is BlockClassBody) return self.members;

    // EmptyClassBody — no members exist
    return const [];
  }
}

/// Safe `.body.members` access for [ClassDeclaration] in analyzer v9.
///
/// In analyzer v9 the `useDeclaringConstructorsAst` feature gate is not
/// enabled by default. Accessing `.body` on class-like declarations throws
/// `UnsupportedError` at runtime. The pre-gate API exposes `.members`
/// directly on the declaration node — this extension tries the modern path
/// first and falls back to the legacy one.
extension SafeClassDeclMembers on ClassDeclaration {
  /// Members declared inside this class.
  ///
  /// Tries `.body.members` (analyzer 10+), falls back to the pre-declaring-
  /// constructors `.members` API (analyzer 9).
  List<ClassMember> get bodyMembers {
    try {
      return body.members;
    } on UnsupportedError {
      // analyzer v9: useDeclaringConstructorsAst gate not enabled,
      // members live directly on the declaration
      try {
        return (this as dynamic).members as List<ClassMember>;
      } catch (_) {
        return const [];
      }
    }
  }

  /// The class name [Token].
  ///
  /// Tries `.namePart.typeName` (analyzer 10+), falls back to `.name`
  /// (analyzer 9 with useDeclaringConstructorsAst disabled).
  Token get nameToken {
    try {
      return namePart.typeName;
    } on UnsupportedError {
      return (this as dynamic).name as Token;
    }
  }

  /// Type parameters from the name part, or `null`.
  ///
  /// Tries `.namePart.typeParameters` (analyzer 10+), falls back to
  /// `.typeParameters` directly on the declaration (analyzer 9).
  TypeParameterList? get nameTypeParameters {
    try {
      return namePart.typeParameters;
    } on UnsupportedError {
      try {
        return (this as dynamic).typeParameters as TypeParameterList?;
      } catch (_) {
        return null;
      }
    }
  }
}

/// Safe `.body.members` access for [EnumDeclaration] in analyzer v9.
///
/// See [SafeClassDeclMembers] for rationale.
extension SafeEnumDeclMembers on EnumDeclaration {
  /// Members declared inside this enum.
  List<ClassMember> get bodyMembers {
    try {
      return body.members;
    } on UnsupportedError {
      try {
        return (this as dynamic).members as List<ClassMember>;
      } catch (_) {
        return const [];
      }
    }
  }

  /// Enum constants declared inside this enum.
  ///
  /// Tries `.body.constants` (analyzer 10+), falls back to the pre-declaring-
  /// constructors `.constants` API (analyzer 9).
  List<EnumConstantDeclaration> get bodyConstants {
    try {
      return body.constants;
    } on UnsupportedError {
      // analyzer v9: useDeclaringConstructorsAst gate not enabled,
      // constants live directly on the declaration
      try {
        return (this as dynamic).constants as List<EnumConstantDeclaration>;
      } catch (_) {
        return const [];
      }
    }
  }

  /// The enum name [Token]. See [SafeClassDeclMembers.nameToken].
  Token get nameToken {
    try {
      return namePart.typeName;
    } on UnsupportedError {
      return (this as dynamic).name as Token;
    }
  }
}

/// Safe `.body.members` access for [MixinDeclaration] in analyzer v9.
///
/// See [SafeClassDeclMembers] for rationale.
extension SafeMixinDeclMembers on MixinDeclaration {
  /// Members declared inside this mixin.
  List<ClassMember> get bodyMembers {
    try {
      return body.members;
    } on UnsupportedError {
      try {
        return (this as dynamic).members as List<ClassMember>;
      } catch (_) {
        return const [];
      }
    }
  }
}

/// Safe `.body.members` access for [ExtensionTypeDeclaration] in analyzer v9.
///
/// See [SafeClassDeclMembers] for rationale.
extension SafeExtensionTypeDeclMembers on ExtensionTypeDeclaration {
  /// Members declared inside this extension type.
  List<ClassMember> get bodyMembers {
    try {
      return body.members;
    } on UnsupportedError {
      try {
        return (this as dynamic).members as List<ClassMember>;
      } catch (_) {
        return const [];
      }
    }
  }

  /// The extension type name [Token]. See [SafeClassDeclMembers.nameToken].
  ///
  /// Uses dynamic access because [ExtensionTypeDeclaration] may not expose
  /// `.namePart` at compile time in all analyzer versions.
  ///
  /// Resolution order, newest shape first:
  /// 1. `.namePart.typeName` (analyzer 14+).
  /// 2. `.primaryConstructor.typeName` (analyzer 13.0.x, which has no
  ///    `namePart` on extension types; `PrimaryConstructorDeclaration`
  ///    implements `ClassNamePart`, so it carries `typeName`).
  /// 3. `.name` (analyzer 9 legacy shape).
  ///
  /// Bug fixed: the old version went straight from a missing `namePart` to
  /// `.name`, which analyzer 13.0.0 also lacks, so it threw
  /// NoSuchMethodError for every extension type on that analyzer.
  Token get nameToken {
    final self = this as dynamic;
    try {
      final part = self.namePart;
      return part.typeName as Token;
    } on UnsupportedError {
      // analyzer 9 with declaring-constructors AST disabled: legacy `.name`.
      return self.name as Token;
    } on NoSuchMethodError {
      // No `namePart` getter (analyzer 13.0.x): the name lives on the
      // primary constructor node instead.
      return _primaryConstructorOrLegacyName(self);
    }
  }

  /// Reads the name from `.primaryConstructor.typeName`, falling back to the
  /// legacy `.name` when that accessor is also absent.
  static Token _primaryConstructorOrLegacyName(dynamic self) {
    try {
      final ctor = self.primaryConstructor;
      return ctor.typeName as Token;
    } on NoSuchMethodError {
      // Neither modern accessor exists: only the legacy shape remains.
      return self.name as Token;
    }
  }
}

/// Safe `.body.members` access for [ExtensionDeclaration] in analyzer v9.
///
/// [ExtensionDeclaration.body] is nullable in some analyzer versions, so
/// this also handles the null case.
extension SafeExtensionDeclMembers on ExtensionDeclaration {
  /// Members declared inside this extension.
  List<ClassMember> get bodyMembers {
    try {
      return body.members;
    } on UnsupportedError {
      try {
        return (this as dynamic).members as List<ClassMember>;
      } catch (_) {
        return const [];
      }
    }
  }
}

/// Backfills `DiagnosticCode.lowerCaseName` for analyzer versions that only
/// expose `name`.
extension DiagnosticCodeLowerCaseCompat on DiagnosticCode {
  /// Canonical snake_case rule name used in config keys and reports.
  String get lowerCaseName {
    // ignore: deprecated_member_use -- .name is the only API in analyzer <12
    final name = this.name;
    if (name.isEmpty) return '';
    // analyzer 9 exposes camelCase names for many lints.
    return name
        .replaceAllMapped(
          RegExp(r'(?<=[a-z0-9])[A-Z]'),
          // group(0) is always non-null for a successful match
          (m) => '_${m.group(0)!}',
        )
        .replaceAll('-', '_')
        .toLowerCase();
  }
}

/// Backfills `ConstructorDeclaration.typeName` for analyzer 9 where the API
/// still exposes `returnType`.
extension ConstructorTypeNameCompat on ConstructorDeclaration {
  Identifier? get typeName {
    final self = this as dynamic;
    try {
      final value = self.typeName;
      if (value is Identifier) return value;
    } on NoSuchMethodError {
      // analyzer 9/11 surface may not expose this getter.
    }
    try {
      final value = self.returnType;
      if (value is Identifier) return value;
    } on NoSuchMethodError {
      // analyzer 12+ surface removed returnType.
    }
    return null;
  }
}

/// Backfills `ExtensionTypeDeclaration.primaryConstructor` for analyzer 9 by
/// reading it from `namePart` when declaring constructors AST is enabled.
extension ExtensionTypePrimaryConstructorCompat on ExtensionTypeDeclaration {
  PrimaryConstructorDeclaration? get primaryConstructor {
    final self = this as dynamic;
    try {
      final value = self.primaryConstructor;
      if (value is PrimaryConstructorDeclaration) return value;
    } on NoSuchMethodError {
      // analyzer versions without this accessor.
    }
    try {
      final part = self.namePart;
      if (part is PrimaryConstructorDeclaration) {
        return part;
      }
    } on UnsupportedError {
      // Legacy extension-type AST shape has no primary constructor node.
    }
    return null;
  }
}
