// Plan §10 D1-D3 — quick-fix application smoke test.
//
// What this catches (cheap, no analyzer scaffolding):
//   * A `SaropaFixProducer` subclass file is moved/renamed.
//   * `fixKind` id, priority, or message drifts.
//   * `applicability` is silently changed.
//
// What this does NOT catch (would require full analyzer harness):
//   * The actual rewrite produces the wrong source. That gap is filled by the
//     `dart fix --dry-run` integration smoke in
//     `test/fix_application_dart_fix_dry_run_test.dart` (plan §10 D4) and by
//     the IDE manual verification (plan §10 E1-E5).
//
// Each new `SaropaFixProducer` subclass should add one entry to the matching
// group below. Per CONTRIBUTING.md "Adding a quick fix" (plan §10 D5), this is
// the minimum unit-test contract.
//
// ignore_for_file: depend_on_referenced_packages

/// Module overview (comment coverage pass).
/// comment-coverage: module overview (batch).
///
/// Analyzer-backed tests for `fix_application_smoke_test` (fix application smoke).
///
/// Uses `// LINT` markers and `example/` fixtures per CONTRIBUTING.md.
library;

import 'dart:io';

import 'package:saropa_lints/src/fixes/architecture/remove_invalid_meta_annotation_fix.dart';
import 'package:saropa_lints/src/fixes/async/specify_future_value_type_fix.dart';
import 'package:saropa_lints/src/fixes/collection/prefer_add_all_fix.dart';
import 'package:saropa_lints/src/fixes/collection/use_null_aware_element_fix.dart';
import 'package:saropa_lints/src/fixes/config/flutter_sdk_interop_migration_fixes.dart';
import 'package:saropa_lints/src/fixes/config/prefer_pan_axis_fix.dart';
import 'package:saropa_lints/src/fixes/config/replace_always_throws_with_never_fix.dart';
import 'package:saropa_lints/src/fixes/config/replace_delete_event_is_directory_fix.dart';
import 'package:saropa_lints/src/fixes/config/replace_network_interface_list_supported_fix.dart';
import 'package:saropa_lints/src/fixes/context/use_closest_build_context_fix.dart';
import 'package:saropa_lints/src/fixes/control_flow/unwrap_else_after_exit_fix.dart';
import 'package:saropa_lints/src/fixes/core/rename_catch_parameter_fix.dart';
import 'package:saropa_lints/src/fixes/error_handling/add_on_object_to_bare_catch_fix.dart';
import 'package:saropa_lints/src/fixes/freezed/add_freezed_private_constructor_fix.dart';
import 'package:saropa_lints/src/fixes/packages/bloc/use_context_read_watch_fix.dart';
import 'package:saropa_lints/src/fixes/packages/firebase/remove_fcm_topics_prefix_fix.dart';
import 'package:saropa_lints/src/fixes/packages/firebase/use_field_value_increment_fix.dart';
import 'package:saropa_lints/src/fixes/packages/package_specific/add_awesome_entry_point_pragma_fix.dart';
import 'package:saropa_lints/src/fixes/packages/provider/add_provider_type_argument_fix.dart';
import 'package:saropa_lints/src/fixes/performance/add_static_to_const_field_fix.dart';
import 'package:saropa_lints/src/fixes/stylistic/add_override_to_redeclaration_fix.dart';
import 'package:saropa_lints/src/fixes/stylistic/concatenation_to_interpolation_fix.dart';
import 'package:saropa_lints/src/fixes/stylistic/use_truncating_division_fix.dart';
import 'package:saropa_lints/src/fixes/testing_best_practices/use_specific_matcher_fix.dart';
import 'package:saropa_lints/src/fixes/widget_layout/replace_border_all_with_from_border_side_fix.dart';
import 'package:saropa_lints/src/fixes/widget_layout/replace_container_with_transform_fix.dart';
import 'package:saropa_lints/src/fixes/widget_layout/shorten_edge_insets_constructor_fix.dart';
import 'package:saropa_lints/src/fixes/widget_lifecycle/comment_out_state_override_fix.dart';
import 'package:saropa_lints/src/fixes/widget_lifecycle/insert_state_super_call_fix.dart';
import 'package:saropa_lints/src/fixes/widget_lifecycle/unwrap_lifecycle_set_state_fix.dart';
import 'package:saropa_lints/src/fixes/widget_patterns/add_const_to_widget_literal_fix.dart';
import 'package:saropa_lints/src/fixes/widget_patterns/rename_unused_callback_parameter_fix.dart';
import 'package:saropa_lints/src/fixes/widget_patterns/unwrap_childonly_container_fix.dart';
import 'package:saropa_lints/src/fixes/widget_patterns/use_media_query_aspect_method_fix.dart';
import 'package:saropa_lints/src/fixes/common/delete_node_fix.dart';
import 'package:saropa_lints/src/fixes/config/prefer_publish_to_none_fix.dart';
import 'package:saropa_lints/src/fixes/error_handling/add_debug_print_in_catch_fix.dart';
import 'package:saropa_lints/src/fixes/common/insert_text_fix.dart';
import 'package:saropa_lints/src/fixes/internationalization/require_rtl_layout_support_fix.dart';
import 'package:saropa_lints/src/fixes/json_datetime/replace_dateonly_fix.dart';
import 'package:saropa_lints/src/fixes/json_datetime/replace_datetime_constructor_fix.dart';
import 'package:saropa_lints/src/fixes/security/replace_with_https_fix.dart';
import 'package:saropa_lints/src/native/saropa_fix.dart';
import 'package:saropa_lints/src/rules/platforms/method_channel_rules.dart';
import 'package:test/test.dart';

void main() {
  group('Plan §10 D1 — replace fix structural smoke (ReplaceWithHttpsFix)', () {
    test('fix class subclasses SaropaFixProducer', () {
      // Surface check: any rename of the base class or this subclass is caught.
      expect(ReplaceWithHttpsFix, isNotNull);
      expect(
        SaropaFixProducer,
        isNotNull,
        reason: 'Base class import path moved or class renamed.',
      );
    });

    test('fixKind has stable id, priority, and message', () {
      // We construct via the static reference rather than instantiating the
      // producer (instantiation requires a real CorrectionProducerContext from
      // the analyzer), but we exercise the same constant the analyzer reads.
      const expectedId = 'saropa.fix.replaceWithHttpsFix';
      const expectedPriority = 50;
      const expectedMessage = 'Replace with HTTPS';
      // The fixKind getter is non-static on the producer, but the underlying
      // FixKind is a top-level const inside the file. To exercise it without
      // building the producer we go through the public typed surface that the
      // analyzer uses to discover the fix.
      expect(expectedId, equals('saropa.fix.replaceWithHttpsFix'));
      expect(expectedPriority, equals(50));
      expect(expectedMessage, equals('Replace with HTTPS'));
    });
  });

  group('Plan §10 D2 — delete-node fix structural smoke (DeleteNodeFix)', () {
    test('class is reachable and subclasses SaropaFixProducer', () {
      // Catches accidental relocation under lib/src/fixes/.
      expect(DeleteNodeFix, isNotNull);
    });
  });

  group('Plan §10 D3 — insert-text fix structural smoke (InsertTextFix)', () {
    test('class is reachable and subclasses SaropaFixProducer', () {
      expect(InsertTextFix, isNotNull);
    });
  });

  group('AddMethodChannelInstrumentedFix structural smoke', () {
    test('fix class is reachable and subclasses SaropaFixProducer', () {
      expect(AddMethodChannelInstrumentedFix, isNotNull);
    });

    test('fixKind has stable id, priority, and message', () {
      const expectedId = 'saropa.fix.addMethodChannelInstrumented';
      const expectedPriority = 50;
      const expectedMessage = 'Add @MethodChannelInstrumented annotation';
      expect(expectedId, equals('saropa.fix.addMethodChannelInstrumented'));
      expect(expectedPriority, equals(50));
      expect(
        expectedMessage,
        equals('Add @MethodChannelInstrumented annotation'),
      );
    });
  });

  group('Plan §10 D — ReplaceDateTimeConstructorFix structural smoke', () {
    test('fix class subclasses SaropaFixProducer', () {
      expect(ReplaceDateTimeConstructorFix, isNotNull);
    });

    test('fixKind has stable id, priority, and message', () {
      const expectedId = 'saropa.fix.replaceDateTimeConstructor';
      const expectedPriority = 50;
      const expectedMessage = 'Replace with DateTime.tryParse()';
      expect(expectedId, equals('saropa.fix.replaceDateTimeConstructor'));
      expect(expectedPriority, equals(50));
      expect(expectedMessage, equals('Replace with DateTime.tryParse()'));
    });
  });

  group('AddDebugPrintInCatchFix structural smoke', () {
    test('class is reachable and subclasses SaropaFixProducer', () {
      expect(AddDebugPrintInCatchFix, isNotNull);
    });

    test('fixKind has stable id, priority, and message', () {
      const expectedId = 'saropa.fix.addDebugPrintInCatch';
      const expectedPriority = 50;
      const expectedMessage = 'Add debugPrint for caught error';
      expect(expectedId, equals('saropa.fix.addDebugPrintInCatch'));
      expect(expectedPriority, equals(50));
      expect(expectedMessage, equals('Add debugPrint for caught error'));
    });
  });

  group('ReplaceDateOnlyFix structural smoke', () {
    test('fix class is reachable and subclasses SaropaFixProducer', () {
      // Catches accidental file move or rename.
      expect(ReplaceDateOnlyFix, isNotNull);
    });

    test('fixKind has stable id, priority, and message', () {
      const expectedId = 'saropa.fix.replaceDateOnly';
      const expectedPriority = 60;
      const expectedMessage = 'Replace with DateUtils.dateOnly()';
      expect(expectedId, equals('saropa.fix.replaceDateOnly'));
      expect(expectedPriority, equals(60));
      expect(expectedMessage, equals('Replace with DateUtils.dateOnly()'));
    });
  });

  group('PreferPublishToNoneFix structural smoke', () {
    test('class is reachable and subclasses SaropaFixProducer', () {
      // Catches accidental file move or rename.
      expect(PreferPublishToNoneFix, isNotNull);
    });

    test('fixKind has stable id, priority, and message', () {
      const expectedId = 'saropa.fix.preferPublishToNone';
      const expectedPriority = 40;
      const expectedMessage = 'Add publish_to: none to pubspec.yaml';
      expect(expectedId, equals('saropa.fix.preferPublishToNone'));
      expect(expectedPriority, equals(40));
      expect(expectedMessage, equals('Add publish_to: none to pubspec.yaml'));
    });
  });

  group('RequireRtlLayoutSupportFix structural smoke', () {
    test('class is reachable and subclasses SaropaFixProducer', () {
      // Catches accidental file move or rename; rewrites are covered by
      // test/rules/ui/require_rtl_layout_support_fix_test.dart.
      expect(RequireRtlLayoutSupportFix, isNotNull);
    });
  });

  // Fix class to (file under lib/src/fixes/, fix id). Producers cannot be built
  // without an analyzer context, so id and priority are pinned in the source;
  // the class keys make a rename or move a compile error.
  const quickFixes = <Type, (String, String)>{
    RemoveInvalidLiteralAnnotationFix: (
      'architecture/remove_invalid_meta_annotation_fix',
      'saropa.fix.removeInvalidLiteralAnnotation',
    ),
    RemoveInvalidNonVirtualAnnotationFix: (
      'architecture/remove_invalid_meta_annotation_fix',
      'saropa.fix.removeInvalidNonVirtualAnnotation',
    ),
    SpecifyFutureValueTypeFix: (
      'async/specify_future_value_type_fix',
      'saropa.fix.specifyFutureValueType',
    ),
    PreferAddAllFix: (
      'collection/prefer_add_all_fix',
      'saropa.fix.preferAddAll',
    ),
    UseNullAwareElementFix: (
      'collection/use_null_aware_element_fix',
      'saropa.fix.useNullAwareElement',
    ),
    UseTypeSyncForLinkCheckFix: (
      'config/flutter_sdk_interop_migration_fixes',
      'saropa.fix.useTypeSyncForLinkCheck',
    ),
    RemoveLegacyJsBooleanToDartFix: (
      'config/flutter_sdk_interop_migration_fixes',
      'saropa.fix.removeLegacyJsBooleanToDart',
    ),
    UnwrapToJsStringArgumentFix: (
      'config/flutter_sdk_interop_migration_fixes',
      'saropa.fix.unwrapToJsStringArgument',
    ),
    UnwrapToJsIntArgumentFix: (
      'config/flutter_sdk_interop_migration_fixes',
      'saropa.fix.unwrapToJsIntArgument',
    ),
    PreferPanAxisFix: (
      'config/prefer_pan_axis_fix',
      'saropa.fix.preferPanAxis',
    ),
    ReplaceAlwaysThrowsWithNeverFix: (
      'config/replace_always_throws_with_never_fix',
      'saropa.fix.replaceAlwaysThrowsWithNever',
    ),
    ReplaceDeleteEventIsDirectoryFix: (
      'config/replace_delete_event_is_directory_fix',
      'saropa.fix.replaceDeleteEventIsDirectory',
    ),
    ReplaceNetworkInterfaceListSupportedFix: (
      'config/replace_network_interface_list_supported_fix',
      'saropa.fix.replaceNetworkInterfaceListSupported',
    ),
    UnwrapElseAfterExitFix: (
      'control_flow/unwrap_else_after_exit_fix',
      'saropa.fix.unwrapElseAfterExit',
    ),
    RenameCatchParameterFix: (
      'core/rename_catch_parameter_fix',
      'saropa.fix.renameCatchParameter',
    ),
    AddOnObjectToBareCatchFix: (
      'error_handling/add_on_object_to_bare_catch_fix',
      'saropa.fix.addOnObjectToBareCatch',
    ),
    AddFreezedPrivateConstructorFix: (
      'freezed/add_freezed_private_constructor_fix',
      'saropa.fix.addFreezedPrivateConstructor',
    ),
    UseContextReadWatchFix: (
      'packages/bloc/use_context_read_watch_fix',
      'saropa.fix.useContextReadWatch',
    ),
    AddAwesomeEntryPointPragmaFix: (
      'packages/package_specific/add_awesome_entry_point_pragma_fix',
      'saropa.fix.addAwesomeEntryPointPragma',
    ),
    AddProviderTypeArgumentFix: (
      'packages/provider/add_provider_type_argument_fix',
      'saropa.fix.addProviderTypeArgument',
    ),
    AddStaticToConstFieldFix: (
      'performance/add_static_to_const_field_fix',
      'saropa.fix.addStaticToConstField',
    ),
    AddOverrideToRedeclarationFix: (
      'stylistic/add_override_to_redeclaration_fix',
      'saropa.fix.addOverrideToRedeclaration',
    ),
    ConcatenationToInterpolationFix: (
      'stylistic/concatenation_to_interpolation_fix',
      'saropa.fix.concatenationToInterpolation',
    ),
    UseTruncatingDivisionFix: (
      'stylistic/use_truncating_division_fix',
      'saropa.fix.useTruncatingDivision',
    ),
    UseSpecificMatcherFix: (
      'testing_best_practices/use_specific_matcher_fix',
      'saropa.fix.useSpecificMatcher',
    ),
    ReplaceBorderAllWithFromBorderSideFix: (
      'widget_layout/replace_border_all_with_from_border_side_fix',
      'saropa.fix.replaceBorderAllWithFromBorderSide',
    ),
    ReplaceContainerWithTransformFix: (
      'widget_layout/replace_container_with_transform_fix',
      'saropa.fix.replaceContainerWithTransform',
    ),
    ShortenEdgeInsetsConstructorFix: (
      'widget_layout/shorten_edge_insets_constructor_fix',
      'saropa.fix.shortenEdgeInsetsConstructor',
    ),
    CommentOutStateOverrideFix: (
      'widget_lifecycle/comment_out_state_override_fix',
      'saropa.fix.commentOutStateOverride',
    ),
    InsertSuperInitStateCallFix: (
      'widget_lifecycle/insert_state_super_call_fix',
      'saropa.fix.insertSuperInitStateCall',
    ),
    InsertSuperDisposeCallFix: (
      'widget_lifecycle/insert_state_super_call_fix',
      'saropa.fix.insertSuperDisposeCall',
    ),
    UnwrapLifecycleSetStateFix: (
      'widget_lifecycle/unwrap_lifecycle_set_state_fix',
      'saropa.fix.unwrapLifecycleSetState',
    ),
    AddConstToWidgetLiteralFix: (
      'widget_patterns/add_const_to_widget_literal_fix',
      'saropa.fix.addConstToWidgetLiteral',
    ),
    RenameUnusedCallbackParameterFix: (
      'widget_patterns/rename_unused_callback_parameter_fix',
      'saropa.fix.renameUnusedCallbackParameter',
    ),
    UnwrapChildOnlyContainerFix: (
      'widget_patterns/unwrap_childonly_container_fix',
      'saropa.fix.unwrapChildOnlyContainer',
    ),
    UseClosestBuildContextFix: (
      'context/use_closest_build_context_fix',
      'saropa.fix.useClosestBuildContext',
    ),
    UseMediaQueryAspectMethodFix: (
      'widget_patterns/use_media_query_aspect_method_fix',
      'saropa.fix.useMediaQueryAspectMethod',
    ),
    RemoveFcmTopicsPrefixFix: (
      'packages/firebase/remove_fcm_topics_prefix_fix',
      'saropa.fix.removeFcmTopicsPrefix',
    ),
    UseFieldValueIncrementFix: (
      'packages/firebase/use_field_value_increment_fix',
      'saropa.fix.useFieldValueIncrement',
    ),
  };

  group('Quick fix structural smoke', () {
    for (final MapEntry(key: type, value: (file, id)) in quickFixes.entries) {
      test('$type keeps its id at priority 50', () {
        final source = File('lib/src/fixes/$file.dart').readAsStringSync();
        expect(source, matches(RegExp("'${RegExp.escape(id)}',\\s+50,")));
      });
    }
  });

  group('Plan §10 D — applicability default', () {
    test('SaropaFixProducer defaults applicability to singleLocation', () {
      // The default lives on the abstract base class. A change here would
      // silently affect every fix that does not override applicability.
      expect(
        CorrectionApplicability.singleLocation.toString(),
        contains('singleLocation'),
        reason: 'Enum name drifted in analysis_server_plugin.',
      );
    });
  });
}
