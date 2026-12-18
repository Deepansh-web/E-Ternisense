"""Run from the backend/ folder:  python -m app.db.smoke_test

Inserts fake data, reads the leaderboard view, then ROLLS BACK,
so your database stays clean.
"""
from sqlalchemy import text

from app.db.models import Match, Stage, Team, TeamMatchResult, Tournament
from app.db.session import SessionLocal

with SessionLocal() as db:
    t = Tournament(name="Smoke Test Cup", scoring_rule_id=1)
    stage = Stage(name="League", stage_order=1, tournament=t)
    m1 = Match(match_number=1, map_name="Erangel", stage=stage)
    m2 = Match(match_number=2, map_name="Miramar", stage=stage)
    teams = [Team(name=f"Test Team {c}") for c in "ABCD"]
    db.add_all([t, stage, m1, m2, *teams])
    db.flush()  # assigns ids without committing

    # (team index, placement, kills) for each match
    for match, rows in ((m1, [(0, 1, 7), (1, 2, 3), (2, 3, 5), (3, 4, 1)]),
                        (m2, [(1, 1, 9), (0, 2, 2), (3, 3, 4), (2, 4, 0)])):
        for i, place, kills in rows:
            db.add(TeamMatchResult(match=match, team_id=teams[i].id,
                                   placement=place, kills=kills))
    db.flush()

    rows = db.execute(text("""
        SELECT rank, team_id, matches_played, wwcd, total_kills, total_points
        FROM stage_leaderboard WHERE stage_id = :sid ORDER BY rank
    """), {"sid": stage.id}).all()
    for r in rows:
        print(r)

    db.rollback()  # nothing is saved
    print("Rolled back. Database unchanged.")
