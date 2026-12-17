"""Shared data types."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Literal, Optional

Source = Literal["live", "schedule"]


@dataclass(frozen=True, order=True)
class Arrival:
    # Sort key first so sorted() orders by time.
    arrival_time: int  # epoch seconds
    trip_id: str = field(compare=False)
    stop_id: str = field(compare=False)
    headsign: str = field(compare=False)
    direction: int = field(compare=False)
    source: Source = field(compare=False)
    delay_seconds: Optional[int] = field(default=None, compare=False)

    def to_api(self) -> dict:
        """Shape defined in docs/API.md."""
        out = {
            "tripId": self.trip_id,
            "arrivalTime": self.arrival_time,
            "headsign": self.headsign,
            "direction": self.direction,
            "source": self.source,
        }
        if self.delay_seconds is not None:
            out["delaySeconds"] = self.delay_seconds
        return out
