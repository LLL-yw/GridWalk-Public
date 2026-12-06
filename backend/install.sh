#!/bin/sh
# Run from the uploaded backend directory with sudo; repeatable deployment.
set -eu
id gridwalk >/dev/null 2>&1 || useradd --system --home-dir /var/lib/gridwalk-cache --shell /usr/sbin/nologin gridwalk
install -d -m 755 /opt/gridwalk-backend
install -m 644 cache_database.py result_updates.py /opt/gridwalk-backend/
install -m 644 indycar_checked_points.json /opt/gridwalk-backend/
install -d -m 755 /opt/gridwalk-backend/practice
install -m 644 ../tools/practice-archive/collect.py ../tools/practice-archive/junior.py ../tools/practice-archive/current.py /opt/gridwalk-backend/practice/
install -m 644 gridwalk-practice@.service gridwalk-practice@.timer /etc/systemd/system/
install -m 644 junior_roster.py /opt/gridwalk-backend/
install -m 644 gridwalk-roster@.service gridwalk-roster@.timer /etc/systemd/system/
install -m 644 season_response.py manufacturer_cache.py manufacturer-race-evidence.json /opt/gridwalk-backend/
install -m 644 ../shared/season-window.json /opt/gridwalk-backend/season-window.json
install -m 644 ../tools/junior-standings/archive-*-source.json published-calendars.json published_data.py /opt/gridwalk-backend/
install -m 644 check_data.py cache_policy.py session_cadence.py /opt/gridwalk-backend/
install -m 644 qualifying_brief.py session_watch.py watch_formula.py watch_indycar.py watch_alkamel.py watch_alkamel_live.py /opt/gridwalk-backend/
install -m 644 session_dispatch.py junior_discovery.py verified_archive.py f2_race_results.py junior_race_pdf.py session_clocks.py /opt/gridwalk-backend/
install -m 644 gridwalk-session@.service gridwalk-session@.timer gridwalk-session-dispatch.service /etc/systemd/system/
install -m 644 meeting_dates.py ../tools/junior-calendar/calendar-source.json /opt/gridwalk-backend/
install -m 644 ../entry/src/main/resources/rawfile/regional-season-standings.json /opt/gridwalk-backend/
install -m 644 formula-race-distances.json junior-verified-results.json junior-race-gaps.json junior-calendar-dates.json verified-race-grids.json wec-race-points.json fe-race-points.json fe-session-results.json /opt/gridwalk-backend/
install -m 644 cache_service.py f1_archive.py collect_f1.py collect_seasons.py upstream.py backup.py requirements.txt season_window.py season_rankings.py series_meetings.py series_official.py series_wikipedia.py series_junior.py race_wikipedia.py junior_calendar_dates.py verified_race_grids.py formula_distance.py indy_manufacturers.py wec_manufacturers.py wec_place_evidence.py wec_race_points.py fe_race_points.py fe_sessions.py /opt/gridwalk-backend/
python3 -m venv /opt/gridwalk-backend/.venv
/opt/gridwalk-backend/.venv/bin/pip install --disable-pip-version-check --index-url https://mirrors.aliyun.com/pypi/simple/ -r /opt/gridwalk-backend/requirements.txt
install -m 644 gridwalk-f1-archive.service gridwalk-f1-archive.timer gridwalk-cache.service gridwalk-refresh.service gridwalk-refresh.timer gridwalk-backup.service gridwalk-backup.timer gridwalk-series@.service gridwalk-series@.timer /etc/systemd/system/
install -m 644 gridwalk-data-check.service gridwalk-data-check.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable gridwalk-cache.service gridwalk-refresh.timer gridwalk-backup.timer
systemctl restart gridwalk-cache.service
systemctl start gridwalk-refresh.timer gridwalk-backup.timer
systemctl enable --now gridwalk-series@fe.timer gridwalk-series@indycar.timer gridwalk-series@wec.timer
systemctl enable --now gridwalk-series@f2.timer gridwalk-series@f3.timer
systemctl enable --now gridwalk-f1-archive.timer
systemctl enable --now gridwalk-practice@f2.timer gridwalk-practice@f3.timer gridwalk-practice@fe.timer gridwalk-practice@wec.timer gridwalk-practice@indycar.timer
systemctl enable --now gridwalk-roster@f1.timer gridwalk-roster@f2.timer gridwalk-roster@f3.timer
systemctl enable --now gridwalk-data-check.timer

systemctl enable --now gridwalk-session-dispatch.service
for series in f1 f2 f3 fe indycar wec; do
    systemctl disable --now "gridwalk-session@$series.timer"
done
