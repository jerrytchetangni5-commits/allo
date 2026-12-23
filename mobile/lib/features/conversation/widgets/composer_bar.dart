import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/formatters.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/features/conversation/providers/conversation_controller.dart';
import 'package:allo/features/conversation/providers/recorder_controller.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/voice_thread.dart';

/// Zone de composition : champ de texte qui grandit, bouton d'envoi animé,
/// et enregistrement vocal.
///
/// Deux façons d'enregistrer :
///  * maintenir le micro : glisser vers la gauche pour annuler, vers le haut
///    pour verrouiller, relâcher pour envoyer ;
///  * toucher le micro une fois : l'enregistrement est verrouillé et des
///    boutons explicites « Annuler » et « Envoyer » apparaissent (alternative
///    accessible aux gestes).
class ComposerBar extends ConsumerStatefulWidget {
  const ComposerBar({super.key, required this.enabled});

  final bool enabled;

  @override
  ConsumerState<ComposerBar> createState() => _ComposerBarState();
}

class _ComposerBarState extends ConsumerState<ComposerBar> {
  final TextEditingController _text = TextEditingController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      final has = _text.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final value = _text.text;
    if (value.trim().isEmpty || !widget.enabled) return;
    AlloHaptics.play(HapticKind.light);
    ref.read(conversationControllerProvider.notifier).sendText(value);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final recorder = ref.watch(recorderControllerProvider);
    final recorderController = ref.read(recorderControllerProvider.notifier);
    final levels = ref.watch(voiceRecorderServiceProvider).levels;
    final busy = recorder.isBusy;

    final Widget action;
    if (busy && recorder.locked) {
      action = _RoundButton(
        key: const ValueKey<String>('send-recording'),
        glyph: AlloGlyph.send,
        label: 'Envoyer la note vocale',
        onPressed: () => recorderController.finish(send: true),
      );
    } else if (!busy && _hasText) {
      action = _RoundButton(
        key: const ValueKey<String>('send-text'),
        glyph: AlloGlyph.send,
        label: 'Envoyer le message',
        onPressed: widget.enabled ? _send : null,
      );
    } else {
      action = _MicButton(
        key: const ValueKey<String>('mic'),
        active: busy,
        enabled: widget.enabled,
        controller: recorderController,
      );
    }

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AlloColors.ink,
        border: Border(top: BorderSide(color: AlloColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AlloSpace.md,
          AlloSpace.sm,
          AlloSpace.md,
          AlloSpace.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (recorder.message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AlloSpace.sm),
                child: NoticeBanner(
                  message: recorder.message!,
                  isError: recorder.phase == RecorderPhase.error,
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: context.motion(AlloMotion.quick),
                    child: busy
                        ? _RecordingInfo(
                            key: const ValueKey<String>('recording'),
                            state: recorder,
                            levels: levels,
                            onCancel: recorderController.cancel,
                          )
                        : _TextInput(
                            key: const ValueKey<String>('text'),
                            controller: _text,
                            enabled: widget.enabled,
                          ),
                  ),
                ),
                const SizedBox(width: AlloSpace.sm),
                AnimatedSwitcher(
                  duration: context.motion(AlloMotion.quick),
                  child: action,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TextInput extends StatelessWidget {
  const _TextInput({super.key, required this.controller, required this.enabled});

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AlloColors.lineStrong),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AlloSpace.lg),
        child: Semantics(
          label: 'Écrire un message',
          child: TextField(
            controller: controller,
            enabled: enabled,
            minLines: 1,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            style: AlloText.chatBody,
            cursorColor: AlloColors.amber,
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 15),
              hintText: enabled ? 'Écrire un message' : 'Chargement…',
              hintStyle: AlloText.chatBody.copyWith(color: AlloColors.mist),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bouton rond d'action (envoyer un texte, envoyer la note enregistrée).
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.onPressed,
  });

  final AlloGlyph glyph;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      minSize: 52,
      child: Container(
        width: 52,
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: enabled ? AlloColors.amber : AlloColors.ash,
        ),
        child: AlloIcon(
          glyph,
          size: 24,
          color: enabled ? AlloColors.ink : AlloColors.mist,
          strokeWidth: 1.8,
        ),
      ),
    );
  }
}

/// Micro : un toucher démarre un enregistrement verrouillé ; un appui long
/// enregistre tant qu'on maintient (glisser ← annuler, ↑ verrouiller).
class _MicButton extends StatelessWidget {
  const _MicButton({
    super.key,
    required this.active,
    required this.enabled,
    required this.controller,
  });

  final bool active;
  final bool enabled;
  final RecorderController controller;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: active ? 'Enregistrement en cours' : 'Enregistrer une note vocale',
      hint: 'Touchez pour démarrer, puis envoyez ou annulez avec les boutons. '
          'Maintenez pour enregistrer en glissant.',
      onTap: enabled ? () => controller.begin(locked: true) : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => controller.begin(locked: true) : null,
        onLongPressStart: enabled ? (_) => controller.begin(locked: false) : null,
        onLongPressMoveUpdate: enabled
            ? (details) {
                final offset = details.offsetFromOrigin;
                controller.armCancel(offset.dx < -80);
                if (offset.dy < -70) controller.lock();
              }
            : null,
        onLongPressEnd: enabled ? (_) => controller.release() : null,
        onLongPressCancel: enabled ? controller.release : null,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Center(
            child: AnimatedContainer(
              duration: context.motion(AlloMotion.quick),
              curve: AlloMotion.emphasized,
              width: active ? 56 : 48,
              height: active ? 56 : 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? AlloColors.amber : Colors.transparent,
                border: Border.all(
                  color: active ? AlloColors.amber : AlloColors.lineStrong,
                ),
              ),
              child: AlloIcon(
                AlloGlyph.mic,
                size: 24,
                color: active ? AlloColors.ink : AlloColors.bone,
                strokeWidth: 1.8,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bandeau d'enregistrement : chronomètre, onde dynamique réelle (niveaux du
/// micro), consigne de geste ou bouton « Annuler » une fois verrouillé.
class _RecordingInfo extends StatelessWidget {
  const _RecordingInfo({
    super.key,
    required this.state,
    required this.levels,
    required this.onCancel,
  });

  final RecorderState state;
  final AudioLevelSource levels;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final starting = state.phase == RecorderPhase.starting;
    final armed = state.cancelArmed;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: AlloSpace.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: armed ? AlloColors.madderSoft : AlloColors.amber.fade(0.7),
        ),
      ),
      child: Row(
        children: [
          if (state.locked)
            Pressable(
              onPressed: onCancel,
              semanticLabel: 'Annuler l’enregistrement',
              haptic: HapticKind.heavy,
              minSize: AlloSpace.touch,
              child: const Padding(
                padding: EdgeInsets.all(AlloSpace.sm),
                child: AlloIcon(
                  AlloGlyph.trash,
                  size: 22,
                  color: AlloColors.madderSoft,
                ),
              ),
            ),
          Semantics(
            label: 'Durée de l’enregistrement',
            value: spokenDuration(state.elapsed),
            child: ExcludeSemantics(
              child: Text(
                formatClock(state.elapsed),
                style: AlloText.timer.copyWith(
                  color: armed ? AlloColors.madderSoft : AlloColors.amber,
                ),
              ),
            ),
          ),
          const SizedBox(width: AlloSpace.md),
          Expanded(
            child: SizedBox(
              height: 36,
              child: VoiceBundle(
                source: levels,
                mode: state.isRecording
                    ? VoiceStreamMode.speaking
                    : VoiceStreamMode.silent,
                color: armed ? AlloColors.madderSoft : AlloColors.bone,
                lines: 7,
              ),
            ),
          ),
          if (!state.locked) ...[
            const SizedBox(width: AlloSpace.sm),
            Flexible(
              child: Text(
                starting
                    ? 'Préparation…'
                    : (armed ? 'Relâchez pour annuler' : '← annuler · ↑ verrouiller'),
                maxLines: 2,
                style: AlloText.caption.copyWith(
                  color: armed ? AlloColors.madderSoft : AlloColors.stone,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
