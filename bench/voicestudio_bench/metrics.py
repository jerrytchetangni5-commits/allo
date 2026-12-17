"""Mesures et restitution : latences par etage, facteur temps reel, memoire."""

from __future__ import annotations

import json
import statistics
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Iterable


@dataclass
class RunResult:
    """Une execution du pipeline pour un segment."""

    stream: int = 0
    run: int = 0
    ok: bool = False
    error: str = ""

    # Textes
    transcript: str = ""
    translation: str = ""

    # Latences (secondes)
    t_stt: float = 0.0
    t_translate: float = 0.0
    t_tts_first_byte: float = 0.0
    t_tts_total: float = 0.0
    latency_first_audio: float = 0.0  # fin de parole -> premier fragment traduit

    # Audio
    audio_in_seconds: float = 0.0
    audio_out_seconds: float = 0.0
    rtf: float = 0.0  # temps de synthese / duree produite
    served_model: str = ""

    # Ressources
    rss_mb: float = 0.0

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass
class Summary:
    runs: list[RunResult] = field(default_factory=list)

    def ok_runs(self) -> list[RunResult]:
        return [run for run in self.runs if run.ok]

    def percentile(self, values: list[float], ratio: float) -> float:
        if not values:
            return 0.0
        ordered = sorted(values)
        index = min(len(ordered) - 1, max(0, round(ratio * (len(ordered) - 1))))
        return ordered[index]

    def stage_values(self, name: str) -> list[float]:
        return [getattr(run, name) for run in self.ok_runs()]

    def report(self) -> dict:
        runs = self.ok_runs()
        first = self.stage_values("latency_first_audio")
        return {
            "segments_total": len(self.runs),
            "segments_ok": len(runs),
            "segments_failed": len(self.runs) - len(runs),
            "errors": sorted({r.error for r in self.runs if r.error}),
            "latency_first_audio": {
                "median": round(statistics.median(first), 3) if first else 0.0,
                "p90": round(self.percentile(first, 0.90), 3),
                "min": round(min(first), 3) if first else 0.0,
                "max": round(max(first), 3) if first else 0.0,
            },
            "stages_median": {
                name: round(statistics.median(self.stage_values(name)), 3)
                for name in (
                    "t_stt",
                    "t_translate",
                    "t_tts_first_byte",
                    "t_tts_total",
                    "rtf",
                )
                if self.stage_values(name)
            },
            "rss_peak_mb": round(max((r.rss_mb for r in runs), default=0.0), 1),
            "served_models": sorted({r.served_model for r in runs if r.served_model}),
        }

    def save(self, path: Path) -> Path:
        path.parent.mkdir(parents=True, exist_ok=True)
        payload = {"summary": self.report(), "runs": [run.to_dict() for run in self.runs]}
        path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        return path

    def print_table(self) -> str:
        head = (
            f"{'#':>3} {'flux':>4} {'stt':>6} {'trad':>6} {'tts1':>6} "
            f"{'tts':>6} {'1er frag':>8} {'rtf':>6} {'ok':>3}"
        )
        lines = [head, "-" * len(head)]
        for run in self.runs:
            lines.append(
                f"{run.run:>3} {run.stream:>4} {run.t_stt:>6.2f} {run.t_translate:>6.2f} "
                f"{run.t_tts_first_byte:>6.2f} {run.t_tts_total:>6.2f} "
                f"{run.latency_first_audio:>8.2f} {run.rtf:>6.2f} "
                f"{'oui' if run.ok else 'NON':>3}"
            )
        return "\n".join(lines)

    def print_summary(self) -> str:
        report = self.report()
        latency = report["latency_first_audio"]
        lines = [
            f"segments         : {report['segments_ok']}/{report['segments_total']} reussis",
            f"1er fragment     : mediane {latency['median']} s | p90 {latency['p90']} s "
            f"| min {latency['min']} s | max {latency['max']} s",
        ]
        for name, value in report["stages_median"].items():
            lines.append(f"  {name:<14} : {value} s")
        if report["rss_peak_mb"]:
            lines.append(f"memoire (pic)    : {report['rss_peak_mb']} Mo (processus du banc)")
        if report["served_models"]:
            lines.append(f"moteurs servis   : {', '.join(report['served_models'])}")
        for error in report["errors"]:
            lines.append(f"erreur           : {error}")
        return "\n".join(lines)


def gating(summary: Summary, threshold: float) -> list[str]:
    """Seuils de l'etape 0 (section 7). Renvoie les criteres non tenus."""
    runs = summary.ok_runs()
    if not runs:
        return ["aucun segment mesure"]
    failed: list[str] = []
    median = statistics.median([r.latency_first_audio for r in runs])
    if median > threshold:
        failed.append(f"mediane du 1er fragment {median:.2f} s > seuil {threshold} s")
    if len(runs) != len(summary.runs):
        failed.append(f"{len(summary.runs) - len(runs)} segment(s) en echec")
    streams = {r.stream for r in runs}
    if len(streams) < 2:
        failed.append("un seul flux mesure : la tenue de deux flux n'est pas prouvee")
    return failed


def values_of(runs: Iterable[RunResult], name: str) -> list[float]:
    return [getattr(run, name) for run in runs]
