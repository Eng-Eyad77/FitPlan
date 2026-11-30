import 'package:fitplan_shared/fitplan_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/network/api_client.dart';
import '../features/exercises/data/exercises_repository.dart';
import '../features/history/application/history_controller.dart';
import '../features/plans/application/plans_controller.dart';
import '../features/progress/application/progress_providers.dart';
import '../features/session/application/active_session_controller.dart';
import '../features/session/application/rest_timer.dart';
import '../l10n/l10n.dart';
import 'router.dart';

class FitPlanApp extends ConsumerStatefulWidget {
  const FitPlanApp({super.key});

  @override
  ConsumerState<FitPlanApp> createState() => _FitPlanAppState();
}

class _FitPlanAppState extends ConsumerState<FitPlanApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // the phone's language changed while the app was open ("same as phone" follows it)
  @override
  void didChangeLocales(List<Locale>? locales) => setState(() {});

  /// Exercise names and steps come from the API in the app's language (Phase 11C), so what was
  /// loaded in the other language is loaded again. The workout in progress keeps its typed values:
  /// only the server's copy is read again.
  void _reloadExerciseText() {
    ref
      ..invalidate(exerciseProvider)
      ..invalidate(planExercisesProvider)
      ..invalidate(recordsProvider)
      ..invalidate(exerciseProgressProvider)
      ..invalidate(sessionComparisonProvider)
      ..invalidate(pastSessionProvider);
    if (ref.read(activeSessionControllerProvider).value != null) {
      ref.read(activeSessionControllerProvider.notifier).refresh().ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    // The rest timer runs from launch, not only on the workout screen: it clears the rest
    // notifications when the app opens on any screen, and handles their buttons (Phase 9).
    ref.listen(restTimerProvider, (_, _) {});
    ref.listen(languageProvider, (before, now) {
      if (before != now) _reloadExerciseText();
    });
    final locale = resolveLocale(
      ref.watch(languageProvider),
      WidgetsBinding.instance.platformDispatcher.locale,
    );
    useStrings(locale);
    final mustUpdate = ref.watch(updateRequiredProvider);

    return MaterialApp.router(
      title: 'FitPlan',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => _RebuildOnLanguage(
        locale: locale,
        child: mustUpdate ? const _UpdateRequiredScreen() : DismissKeyboard(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}

/// Screens read their text from [l10n], which doesn't tell Flutter when it changes.
/// So when the language changes, every widget on screen (open sheets included) builds again.
class _RebuildOnLanguage extends StatefulWidget {
  const _RebuildOnLanguage({required this.locale, required this.child});

  final Locale locale;
  final Widget child;

  @override
  State<_RebuildOnLanguage> createState() => _RebuildOnLanguageState();
}

class _RebuildOnLanguageState extends State<_RebuildOnLanguage> {
  @override
  void didUpdateWidget(_RebuildOnLanguage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locale != widget.locale) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        void rebuild(Element element) {
          element.markNeedsBuild();
          element.visitChildren(rebuild);
        }

        (context as Element).visitChildren(rebuild);
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Tapping anywhere outside a text field closes the keyboard.
/// The iPhone number pad has no Done key, so without this it stays open over the screen.
/// Buttons and fields still get their taps first.
class DismissKeyboard extends StatelessWidget {
  const DismissKeyboard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: child,
    );
  }
}

/// Shown instead of every screen once the server says this version is too old (F-16).
/// The button opens the store page (Google Play, or the App Store page the server sent); without one there is no button.
class _UpdateRequiredScreen extends ConsumerWidget {
  const _UpdateRequiredScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final update = ref.watch(updateRequiredProvider.notifier);
    final storeUrl = update.storeUrl;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.system_update_rounded, size: 64, color: theme.colorScheme.primary),
                const SizedBox(height: AppSpacing.xl),
                Text(l10n.updateRequiredTitle, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
                const SizedBox(height: AppSpacing.md),
                Text(l10n.updateRequiredBody(update.storeName), style: theme.textTheme.bodyLarge, textAlign: TextAlign.center),
                if (storeUrl != null) ...[
                  const SizedBox(height: AppSpacing.xxl),
                  FilledButton(
                    onPressed: () => launchUrl(Uri.parse(storeUrl), mode: LaunchMode.externalApplication),
                    child: Text(l10n.updateNow),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
