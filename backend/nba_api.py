"""NBA schedule adapter. Uses the NBA Stats scoreboard feed; no synthetic picks."""
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import httpx
from fastapi import APIRouter, Query

router = APIRouter(prefix="/nba", tags=["NBA"])
ET = ZoneInfo("America/New_York")
TAIPEI = ZoneInfo("Asia/Taipei")
NBA_SCOREBOARD_URL = "https://stats.nba.com/stats/scoreboardv2"
HEADERS = {
    "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/120 Safari/537.36",
    "Referer": "https://www.nba.com/",
    "Origin": "https://www.nba.com",
    "Accept": "application/json, text/plain, */*",
}


def _rows(payload: dict, name: str) -> list[dict]:
    sets = payload.get("resultSets") or payload.get("resultSet") or []
    if isinstance(sets, dict):
        sets = [sets]
    for result in sets:
        if result.get("name") == name:
            headers = result.get("headers") or []
            return [dict(zip(headers, row)) for row in (result.get("rowSet") or [])]
    return []


async def _scoreboard(client: httpx.AsyncClient, game_date: date) -> dict:
    response = await client.get(
        NBA_SCOREBOARD_URL,
        params={"GameDate": game_date.isoformat(), "LeagueID": "00", "DayOffset": "0"},
        headers=HEADERS,
    )
    response.raise_for_status()
    return response.json()


@router.get("/games")
async def nba_games(date_taipei: str | None = Query(default=None, alias="date")):
    """Return NBA games whose scheduled UTC tip-off falls on the requested Taipei date."""
    try:
        target = date.fromisoformat(date_taipei) if date_taipei else datetime.now(TAIPEI).date()
    except ValueError:
        return {"league": "NBA", "date": date_taipei, "games": [], "status": "invalid_date"}

    # A Taipei calendar day overlaps two US Eastern dates. Query both to avoid
    # dropping late-night/early-morning games at the date boundary.
    et_dates = {target - timedelta(days=1), target}
    games: dict[str, dict] = {}
    try:
        async with httpx.AsyncClient(timeout=18.0) as client:
            for et_day in sorted(et_dates):
                payload = await _scoreboard(client, et_day)
                headers = _rows(payload, "GameHeader")
                lines = _rows(payload, "LineScore")
                by_team = {str(row.get("TEAM_ID")): row for row in lines}
                for row in headers:
                    game_id = str(row.get("GAME_ID") or "")
                    if not game_id:
                        continue
                    away = by_team.get(str(row.get("VISITOR_TEAM_ID")), {})
                    home = by_team.get(str(row.get("HOME_TEAM_ID")), {})
                    # GAME_DATE_EST is often midnight Eastern rather than tip-off.
                    # Prefer the status clock (e.g. "7:30 pm ET") when available.
                    status_text = str(row.get("GAME_STATUS_TEXT") or "")
                    start_utc = None
                    try:
                        parsed_tip = datetime.strptime(
                            f"{et_day.isoformat()} {status_text}", "%Y-%m-%d %I:%M %p ET"
                        ).replace(tzinfo=ET)
                        start_utc = parsed_tip.astimezone(ZoneInfo("UTC"))
                    except ValueError:
                        pass
                    taipei_start = start_utc.astimezone(TAIPEI) if start_utc else None
                    # Games on the prior Eastern date are normally the target
                    # Taipei date. Completed games may no longer expose tip-off time.
                    if taipei_start and taipei_start.date() != target:
                        continue
                    if not taipei_start and et_day != target - timedelta(days=1):
                        continue
                    games[game_id] = {
                        "id": game_id,
                        "league": "NBA",
                        "date_taipei": taipei_start.date().isoformat() if taipei_start else target.isoformat(),
                        "start_time_taipei": taipei_start.isoformat() if taipei_start else None,
                        "away_team": " ".join(filter(None, [away.get("TEAM_CITY"), away.get("TEAM_NAME")])) or str(row.get("VISITOR_TEAM_ID") or "TBD"),
                        "away_abbreviation": away.get("TEAM_ABBREVIATION"),
                        "away_score": away.get("PTS"),
                        "home_team": " ".join(filter(None, [home.get("TEAM_CITY"), home.get("TEAM_NAME")])) or str(row.get("HOME_TEAM_ID") or "TBD"),
                        "home_abbreviation": home.get("TEAM_ABBREVIATION"),
                        "home_score": home.get("PTS"),
                        "status": row.get("GAME_STATUS_TEXT") or "Scheduled",
                        "arena": row.get("ARENA_NAME"),
                        "source": "NBA Stats API",
                    }
        ordered = sorted(games.values(), key=lambda item: item.get("start_time_taipei") or "")
        return {"league": "NBA", "date": target.isoformat(), "games": ordered,
                "count": len(ordered), "source": "NBA Stats API", "status": "ok"}
    except (httpx.HTTPError, ValueError, KeyError) as exc:
        return {"league": "NBA", "date": target.isoformat(), "games": [],
                "count": 0, "source": "NBA Stats API", "status": "source_unavailable",
                "message": f"NBA 官方賽程來源暫時無法取得：{type(exc).__name__}"}


@router.get("/analysis/status")
def nba_analysis_status():
    return {
        "league": "NBA",
        "model": "NBA-quant-v1",
        "status": "NO_BET",
        "message": "NBA 盤口、球員傷兵與球隊進階數據尚未完成同步及回測；目前不產生投注推薦。",
        "required_inputs": ["team_ratings", "pace", "offensive_rating", "defensive_rating",
                           "injury_report", "rest_days", "market_odds"],
    }
