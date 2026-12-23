import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/date_format.dart';
import 'package:allo/core/utils/formatters.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/conversation/providers/voice_playback_controller.dart';
import 'package:allo/features/conversation/widgets/bubble_shape.dart';
import 'package:allo/features/conversation/widgets/transcript_panel.dart';
import 'package:allo/features/conversation/widgets/waveform_view.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/voice_note.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/contact_avatar.dart';
import 'package:allo/shared/widgets/delivery_glyph.dart';
import 'package:allo/shared/widgets/thread_progress.dart';
import 'package:allo/shared/widgets/underline_tabs.dart';

/// Note vocale : le composant signature d'Allo. Un panneau sombre qui porte
/// l'avatar, la lecture, la forme d'onde, les durées, la paire de langues, la
/// bascule « Voix traduite / Audio original », la mention « synthétique » et
/// la transcription dépliable. Pendant le traitement : le fil qui avance et
/// l'étape écrite ; en cas d'échec : la raison et, si possible, de quoi
/// réessayer.
class VoiceNoteBubble extends ConsumerStatefulWidget {
  const VoiceNoteBubble({
    super.key,
    required this.message,
    required this.mine,
    required this.senderName,
    required this.onRetry,
    this.senderImageUrl,
  });

  final VoiceMessage message;
  final bool mine;
  final String senderName;
  final String? senderImageUrl;
  final VoidCallback onRetry;

  @override
  ConsumerState<VoiceNoteBubble> createState() => _VoiceNoteBubbleState();
}

class _VoiceNoteBubbleState extends ConsumerState<VoiceNoteBubble> {
  bool _showTranscript = false;

  String _summary(VoiceNote note, VoiceTrack track) {
    final buffer = StringBuffer(
      'Note vocale ${widget.mine ? 'envoyée' : 'de ${widget.senderName}'}, '
      'durée ${spokenDuration(note.originalDuration)}, '
      'langue ${note.originalLanguage.frenchName}',
    );
    if (note.hasTranslation) {
      buffer.write(', traduite en ${note.translatedLanguage?.frenchName ?? ''}');
    }
    if (note.isWorking) buffer.write('. Traduction et clonage en cours');
    if (note.stage == VoiceStage.failed) buffer.write('. Échec du traitement');
    if (!note.isWorking && note.stage != VoiceStage.failed) {
      buffer.write(
        track == VoiceTrack.translated
            ? '. Voix traduite sélectionnée'
            : '. Audio original sélectionné',
      );
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final note = message.note;
    final mine = widget.mine;

    final selected = ref.watch(
      voicePlaybackProvider.select((s) => s.selectedTracks[message.id]),
    );
    final progress = ref.watch(
      voicePlaybackProvider.select((s) => s.progressOf(message.id)),
    );
    final active = ref.watch(
      voicePlaybackProvider.select((s) => s.isActive(message.id)),
    );
    final playbackError = ref.watch(
      voicePlaybackProvider.select((s) => s.hasError(message.id)),
    );
    final playback = ref.read(voicePlaybackProvider.notifier);

    final track = resolveTrack(message, mine: mine, selected: selected);
    final accent = track == VoiceTrack.translated
        ? AlloChatColors.translatedVoice
        : AlloChatColors.originalVoice;
    final duration = note.durationOf(track);
    final position = duration * progress;
    final canPlay = note.audioOf(track) != null;
    final time = formatTime(message.createdAt);
    final failedToSend = mine && message.delivery == MessageDelivery.failed;
    final hasTranscript = note.originalTranscript != null ||
        note.translatedTranscript != null ||
        note.stage == VoiceStage.available;

    final Widget status;
    if (note.isWorking) {
      status = _ProcessingStrip(
        key: ValueKey<VoiceStage>(note.stage),
        stage: note.stage,
        senderName: widget.senderName,
        senderImageUrl: widget.senderImageUrl,
      );
    } else if (note.stage == VoiceStage.failed) {
      status = _FailureStrip(
        key: const ValueKey<String>('failed'),
        message: note.failureMessage,
        canRetry: failedToSend,
        onRetry: widget.onRetry,
      );
    } else {
      status = const SizedBox.shrink(key: ValueKey<String>('ready'));
    }

    return Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: bubbleMaxWidth(context, factor: 0.9)),
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: _summary(note, track),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AlloChatColors.voiceFill,
                borderRadius: bubbleRadius(mine: mine),
                border: Border.all(
                  color: mine
                      ? AlloChatColors.voiceBorderSent
                      : AlloChatColors.voiceBorder,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AlloSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSize(
                      duration: context.motion(AlloMotion.base),
                      curve: AlloMotion.emphasized,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: context.motion(AlloMotion.base),
                        transitionBuilder: (child, animation) =>
                            FadeTransition(opacity: animation, child: child),
                        child: status,
                      ),
                    ),
                    if (note.hasOriginal) ...[
                      if (note.isWorking || note.stage == VoiceStage.failed)
                        const SizedBox(height: AlloSpace.md),
                      Row(
                        children: [
                          ContactAvatar(
                            name: widget.senderName,
                            imageUrl: widget.senderImageUrl,
                            size: AlloSize.avatarSm,
                          ),
                          const SizedBox(width: AlloSpace.sm),
                          _PlayButton(
                            active: active,
                            accent: accent,
                            label: active
                                ? 'Mettre en pause la note vocale'
                                : (track == VoiceTrack.translated
                                    ? 'Lire la note vocale, voix traduite'
                                    : 'Lire la note vocale, audio original'),
                            onPressed: canPlay
                                ? () => playback.toggle(message, mine: mine)
                                : null,
                          ),
                          const SizedBox(width: AlloSpace.sm),
                          Expanded(
                            child: WaveformView(
                              peaks: note.peaks,
                              progress: progress,
                              playedColor: accent,
                              remainingColor: accent.fade(0.35),
                              onSeek: canPlay
                                  ? (fraction) => playback.seekTo(
                                        message,
                                        fraction,
                                        mine: mine,
                                      )
                                  : null,
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(
                          left: AlloSize.avatarSm +
                              AlloSize.playButton +
                              2 * AlloSpace.sm,
                          top: AlloSpace.xs,
                        ),
                        child: Row(
                          children: [
                            Semantics(
                              label: 'Position de lecture',
                              value:
                                  '${spokenDuration(position)} sur ${spokenDuration(duration)}',
                              child: ExcludeSemantics(
                                child: Text(
                                  '${formatClock(position)} / ${formatClock(duration)}',
                                  style: AlloText.stamp
                                      .copyWith(color: AlloColors.stone),
                                ),
                              ),
                            ),
                            const Spacer(),
                            _LanguagePair(note: note),
                          ],
                        ),
                      ),
                      const SizedBox(height: AlloSpace.sm),
                      UnderlineTabs<VoiceTrack>(
                        semanticLabel: 'Piste audio',
                        expand: true,
                        tabs: [
                          UnderlineTab(
                            value: VoiceTrack.translated,
                            label: 'Voix traduite',
                            glyph: AlloGlyph.translate,
                            enabled: note.hasTranslation,
                          ),
                          const UnderlineTab(
                            value: VoiceTrack.original,
                            label: 'Audio original',
                            glyph: AlloGlyph.voice,
                          ),
                        ],
                        selected: track,
                        onChanged: (value) =>
                            playback.selectTrack(message, value, mine: mine),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: AlloSpace.xs),
                        child: Text(
                          track == VoiceTrack.translated
                              ? 'Voix synthétique générée par IA'
                                  '${AlloConfig.isDemo ? ' · simulation' : ''}'
                              : (AlloConfig.isDemo || note.peaksSimulated
                                  ? 'Audio de démonstration, aucun son réel'
                                  : 'Enregistrement original'),
                          style: AlloText.caption.copyWith(color: AlloColors.mist),
                        ),
                      ),
                      if (playbackError)
                        Padding(
                          padding: const EdgeInsets.only(top: AlloSpace.xs),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              'Lecture impossible pour le moment.',
                              style: AlloText.caption
                                  .copyWith(color: AlloChatColors.failure),
                            ),
                          ),
                        ),
                    ],
                    if (hasTranscript) ...[
                      Pressable(
                        onPressed: () =>
                            setState(() => _showTranscript = !_showTranscript),
                        semanticLabel: _showTranscript
                            ? 'Masquer la transcription'
                            : 'Afficher la transcription',
                        haptic: HapticKind.selection,
                        focusRadius: AlloRadius.sm,
                        minSize: 36,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Transcription',
                              style: AlloText.label
                                  .copyWith(color: AlloColors.stone),
                            ),
                            const SizedBox(width: AlloSpace.xs),
                            AnimatedRotation(
                              turns: _showTranscript ? 0.5 : 0,
                              duration: context.motion(AlloMotion.base),
                              child: const AlloIcon(
                                AlloGlyph.chevronDown,
                                size: 16,
                                color: AlloColors.stone,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedSize(
                        duration: context.motion(AlloMotion.base),
                        curve: AlloMotion.emphasized,
                        alignment: Alignment.topLeft,
                        child: _showTranscript
                            ? Padding(
                                padding:
                                    const EdgeInsets.only(top: AlloSpace.xs),
                                child: TranscriptPanel(note: note),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    ],
                    const SizedBox(height: AlloSpace.xs),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          time,
                          style: AlloText.stamp.copyWith(color: AlloColors.mist),
                        ),
                        if (mine) ...[
                          const SizedBox(width: AlloSpace.xs),
                          DeliveryGlyph(message.delivery),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (failedToSend && note.stage != VoiceStage.failed)
          Pressable(
            onPressed: widget.onRetry,
            semanticLabel: 'Réessayer l’envoi de la note vocale',
            focusRadius: AlloRadius.sm,
            minSize: 36,
            child: Padding(
              padding: const EdgeInsets.only(top: AlloSpace.xs),
              child: Text(
                'Échec de l’envoi · Réessayer',
                style: AlloText.caption.copyWith(color: AlloChatColors.failure),
              ),
            ),
          ),
      ],
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.active,
    required this.accent,
    required this.label,
    required this.onPressed,
  });

  final bool active;
  final Color accent;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      minSize: AlloSize.playButton,
      child: AnimatedContainer(
        duration: context.motion(AlloMotion.quick),
        width: AlloSize.playButton,
        height: AlloSize.playButton,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: enabled ? accent : AlloColors.ash,
        ),
        child: AlloIcon(
          active ? AlloGlyph.pause : AlloGlyph.play,
          size: 20,
          color: enabled ? AlloColors.ink : AlloColors.mist,
          strokeWidth: 1.8,
        ),
      ),
    );
  }
}

class _LanguagePair extends StatelessWidget {
  const _LanguagePair({required this.note});

  final VoiceNote note;

  @override
  Widget build(BuildContext context) {
    final translated = note.translatedLanguage;
    final style = AlloText.stamp.copyWith(color: AlloColors.stone);
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(note.originalLanguage.short, style: style),
          if (translated != null) ...[
            const SizedBox(width: AlloSpace.xs),
            const AlloIcon(
              AlloGlyph.translate,
              size: 14,
              color: AlloChatColors.translatedVoice,
            ),
            const SizedBox(width: AlloSpace.xs),
            Text(translated.short, style: style),
          ],
        ],
      ),
    );
  }
}

class _ProcessingStrip extends StatelessWidget {
  const _ProcessingStrip({
    super.key,
    required this.stage,
    required this.senderName,
    required this.senderImageUrl,
  });

  final VoiceStage stage;
  final String senderName;
  final String? senderImageUrl;

  @override
  Widget build(BuildContext context) {
    final headline =
        stage == VoiceStage.uploading ? 'Envoi…' : 'Traduction et clonage en cours…';
    final caption = switch (stage) {
      VoiceStage.transcribing => 'Transcription',
      VoiceStage.translating => 'Traduction',
      VoiceStage.synthesizing => 'Synthèse vocale',
      _ => null,
    };
    final determinate = caption != null;
    return Row(
      children: [
        ContactAvatar(
          name: senderName,
          imageUrl: senderImageUrl,
          size: AlloSize.avatarSm,
        ),
        const SizedBox(width: AlloSpace.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                label: caption == null ? headline : '$headline $caption',
                child: ExcludeSemantics(
                  child: Text(
                    headline,
                    style: AlloText.label.copyWith(color: AlloColors.amber),
                  ),
                ),
              ),
              if (caption != null)
                ExcludeSemantics(
                  child: Text(
                    caption,
                    style: AlloText.caption.copyWith(color: AlloColors.stone),
                  ),
                ),
              const SizedBox(height: AlloSpace.xs),
              ThreadProgress(
                value: determinate ? stage.progress : null,
                height: 1.5,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FailureStrip extends StatelessWidget {
  const _FailureStrip({
    super.key,
    required this.message,
    required this.canRetry,
    required this.onRetry,
  });

  final String? message;
  final bool canRetry;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AlloIcon(
              AlloGlyph.alert,
              size: 18,
              color: AlloChatColors.failure,
            ),
            const SizedBox(width: AlloSpace.sm),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Échec du traitement',
                      style: AlloText.label
                          .copyWith(color: AlloChatColors.failure),
                    ),
                    Text(
                      message ?? 'La note vocale n’a pas pu être traitée.',
                      style: AlloText.caption.copyWith(color: AlloColors.stone),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (canRetry) ...[
          const SizedBox(height: AlloSpace.sm),
          AlloButton(
            label: 'Réessayer l’envoi',
            variant: AlloButtonVariant.outline,
            expand: false,
            height: 44,
            onPressed: onRetry,
          ),
        ],
      ],
    );
  }
}
