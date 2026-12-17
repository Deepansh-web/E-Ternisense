-- E-TourneySense: Phase 0 schema (PostgreSQL 16)
-- Place at: backend/app/db/schema.sql

-- ======================================================
-- 1. SCORING RULES (data, not code)
-- ======================================================
CREATE TABLE scoring_rules (
    id            SERIAL PRIMARY KEY,
    name          TEXT NOT NULL UNIQUE,          -- e.g. 'standard-8-point'
    kill_points   NUMERIC(4,1) NOT NULL DEFAULT 1
);

CREATE TABLE placement_points (
    scoring_rule_id INT NOT NULL REFERENCES scoring_rules(id) ON DELETE CASCADE,
    placement       SMALLINT NOT NULL CHECK (placement BETWEEN 1 AND 25),
    points          NUMERIC(4,1) NOT NULL,
    PRIMARY KEY (scoring_rule_id, placement)
);

-- ======================================================
-- 2. COMPETITION STRUCTURE
-- ======================================================
CREATE TABLE tournaments (
    id              SERIAL PRIMARY KEY,
    name            TEXT NOT NULL,               -- 'BGMI Masters Series 2026'
    organizer       TEXT,
    start_date      DATE,
    end_date        DATE,
    status          TEXT NOT NULL DEFAULT 'upcoming'
                    CHECK (status IN ('upcoming','live','completed')),
    scoring_rule_id INT REFERENCES scoring_rules(id),
    UNIQUE (name, start_date)
);

CREATE TABLE stages (
    id             SERIAL PRIMARY KEY,
    tournament_id  INT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
    name           TEXT NOT NULL,                -- 'League Stage', 'Grand Finals'
    stage_order    SMALLINT NOT NULL,
    scoring_rule_id INT REFERENCES scoring_rules(id),  -- optional override
    UNIQUE (tournament_id, stage_order)
);

CREATE TABLE matches (
    id            SERIAL PRIMARY KEY,
    stage_id      INT NOT NULL REFERENCES stages(id) ON DELETE CASCADE,
    group_name    TEXT,                          -- 'Group A', NULL if single lobby
    match_number  SMALLINT NOT NULL,
    map_name      TEXT,                          -- 'Erangel', 'Miramar', 'Rondo'
    played_at     TIMESTAMPTZ,
    UNIQUE (stage_id, group_name, match_number)
);

-- ======================================================
-- 3. PEOPLE AND TEAMS
-- ======================================================
CREATE TABLE teams (
    id          SERIAL PRIMARY KEY,
    name        TEXT NOT NULL UNIQUE,
    short_name  TEXT,                            -- 'GE', 'S8UL'
    logo_url    TEXT
);

CREATE TABLE players (
    id        SERIAL PRIMARY KEY,
    ign       TEXT NOT NULL,                     -- in-game name
    real_name TEXT,
    UNIQUE (ign)
);

-- Rosters belong to a tournament, because players change teams.
CREATE TABLE team_rosters (
    tournament_id INT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
    team_id       INT NOT NULL REFERENCES teams(id),
    player_id     INT NOT NULL REFERENCES players(id),
    role          TEXT,                          -- 'IGL', 'Fragger', 'Support'
    PRIMARY KEY (tournament_id, team_id, player_id)
);

-- ======================================================
-- 4. SOURCES (where each fact came from)
-- ======================================================
CREATE TABLE videos (
    id            SERIAL PRIMARY KEY,
    youtube_id    TEXT NOT NULL UNIQUE,
    title         TEXT,
    channel_name  TEXT,
    published_at  TIMESTAMPTZ,
    is_live       BOOLEAN NOT NULL DEFAULT FALSE,
    duration_sec  INT,
    tournament_id INT REFERENCES tournaments(id),
    processed_at  TIMESTAMPTZ
);

-- ======================================================
-- 5. FACTS: raw scoreboard values only
-- ======================================================
CREATE TABLE team_match_results (
    match_id      INT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
    team_id       INT NOT NULL REFERENCES teams(id),
    placement     SMALLINT NOT NULL CHECK (placement BETWEEN 1 AND 25),
    kills         SMALLINT NOT NULL CHECK (kills >= 0),
    -- provenance
    source_video_id INT REFERENCES videos(id),
    source_timestamp_sec INT,                    -- where in the video we read it
    confidence      REAL CHECK (confidence BETWEEN 0 AND 1),
    verified        BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (match_id, team_id),
    UNIQUE (match_id, placement)                 -- two teams cannot share a rank
);

CREATE TABLE player_match_stats (
    match_id        INT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
    player_id       INT NOT NULL REFERENCES players(id),
    team_id         INT NOT NULL REFERENCES teams(id),
    kills           SMALLINT NOT NULL DEFAULT 0 CHECK (kills >= 0),
    assists         SMALLINT,
    damage          INT,
    survival_sec    INT,
    knocks          SMALLINT,
    source_video_id INT REFERENCES videos(id),
    source_timestamp_sec INT,
    confidence      REAL CHECK (confidence BETWEEN 0 AND 1),
    PRIMARY KEY (match_id, player_id)
);

CREATE INDEX idx_tmr_team   ON team_match_results(team_id);
CREATE INDEX idx_pms_player ON player_match_stats(player_id);
CREATE INDEX idx_matches_stage ON matches(stage_id);

-- ======================================================
-- 6. DERIVED DATA: views, never stored totals
-- ======================================================
CREATE VIEW team_match_points AS
SELECT
    r.match_id,
    r.team_id,
    r.placement,
    r.kills,
    COALESCE(pp.points, 0)                         AS placement_points,
    r.kills * sr.kill_points                       AS kill_points,
    COALESCE(pp.points, 0) + r.kills * sr.kill_points AS total_points
FROM team_match_results r
JOIN matches m   ON m.id = r.match_id
JOIN stages s    ON s.id = m.stage_id
JOIN tournaments t ON t.id = s.tournament_id
JOIN scoring_rules sr ON sr.id = COALESCE(s.scoring_rule_id, t.scoring_rule_id)
LEFT JOIN placement_points pp
       ON pp.scoring_rule_id = sr.id AND pp.placement = r.placement;

CREATE VIEW stage_leaderboard AS
SELECT
    s.id                              AS stage_id,
    p.team_id,
    COUNT(*)                          AS matches_played,
    SUM(p.placement_points)           AS placement_points,
    SUM(p.kills)                      AS total_kills,
    SUM(p.total_points)               AS total_points,
    COUNT(*) FILTER (WHERE p.placement = 1) AS wwcd,
    RANK() OVER (
        PARTITION BY s.id
        ORDER BY SUM(p.total_points) DESC,
                 COUNT(*) FILTER (WHERE p.placement = 1) DESC,
                 SUM(p.placement_points) DESC,
                 SUM(p.kills) DESC
    )                                 AS rank
FROM team_match_points p
JOIN matches m ON m.id = p.match_id
JOIN stages s  ON s.id = m.stage_id
GROUP BY s.id, p.team_id;

-- ======================================================
-- 7. SEED: one common scoring system (verify per tournament!)
-- ======================================================
INSERT INTO scoring_rules (name, kill_points) VALUES ('standard-8-point', 1);
INSERT INTO placement_points (scoring_rule_id, placement, points)
SELECT 1, v.placement, v.points
FROM (VALUES (1,10),(2,6),(3,5),(4,4),(5,3),(6,2),(7,1),(8,1)) AS v(placement, points);
