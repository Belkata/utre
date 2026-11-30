//! A JSON export of the current state, so the data is never locked in (plan/10, M6).
//!
//! This is a read-only snapshot of what the user sees (lists, nested tags, saved filters,
//! tasks with their checklist, reminders and repeat history, Trash included), not the
//! op-log. It writes no ops and leaves device-local state (sync keys, peers, Google
//! calendars and tokens, per-device settings) out. Keys are sorted and the output is
//! pretty-printed with two spaces, so two exports diff cleanly.

use std::collections::HashMap;

use chrono::{DateTime, SecondsFormat, Utc};
use chrono_tz::Tz;
use serde_json::{Value, json};

use crate::reminder::ReminderKind;
use crate::task::{TASK_COLUMNS, Task, query_tasks};
use crate::{Result, Store};

/// Bumped when a field changes meaning or goes away (adding fields does not bump it).
pub const EXPORT_FORMAT_VERSION: u32 = 1;

fn iso(ms: i64) -> Value {
    DateTime::from_timestamp_millis(ms)
        .map(|d| Value::from(d.to_rfc3339_opts(SecondsFormat::Millis, true)))
        .unwrap_or(Value::Null)
}

/// A schedule date for reading: `YYYY-MM-DD` for all-day tasks (floating), else RFC 3339
/// in the task's own zone (UTC if it has none).
fn readable(ms: Option<i64>, t: &Task) -> Value {
    let Some(ms) = ms else { return Value::Null };
    let Some(utc) = DateTime::from_timestamp_millis(ms) else {
        return Value::Null;
    };
    if t.all_day {
        return utc.date_naive().to_string().into();
    }
    match t.tz.as_deref().and_then(|z| z.parse::<Tz>().ok()) {
        Some(tz) => utc
            .with_timezone(&tz)
            .to_rfc3339_opts(SecondsFormat::Secs, false)
            .into(),
        None => utc.to_rfc3339_opts(SecondsFormat::Secs, true).into(),
    }
}

impl Store {
    /// One versioned JSON document of the current state (see the module docs).
    ///
    /// Layout: `format`, `version`, `exported_at`, `schema` (the database's schema
    /// version), then `lists` and `tags` (both in sidebar order, tags as a tree walk),
    /// `filters` (sidebar order, each with `id` and the same definition JSON the app
    /// uses) and `tasks` (oldest first). Times are epoch ms (`*_at`) unless named
    /// `exported_at`, `start` or `due`, which are readable strings.
    pub fn export_json(&self) -> Result<String> {
        // One read transaction, so the lists, tags and tasks come from the same moment.
        self.conn.execute_batch("BEGIN")?;
        let doc = self.export_value();
        let _ = self.conn.execute_batch("ROLLBACK");
        Ok(serde_json::to_string_pretty(&doc?)? + "\n")
    }

    fn export_value(&self) -> Result<Value> {
        let schema: i64 = self
            .conn
            .pragma_query_value(None, "user_version", |r| r.get(0))?;

        let lists: Vec<Value> = self
            .lists(true)?
            .into_iter()
            .map(|l| {
                json!({
                    "id": l.id, "name": l.name, "color": l.color,
                    "icon": l.icon, "archived": l.archived,
                })
            })
            .collect();

        let tags = self.tags()?;
        let tag_path: HashMap<&str, &str> = tags
            .iter()
            .map(|t| (t.id.as_str(), t.path.as_str()))
            .collect();
        let tags_json: Vec<Value> = tags
            .iter()
            .map(|t| {
                json!({
                    "id": t.id, "name": t.name, "path": t.path,
                    "parent_id": t.parent_id, "color": t.color, "icon": t.icon,
                })
            })
            .collect();

        let filters: Vec<Value> = self
            .filters()?
            .into_iter()
            .map(|f| {
                let mut v = serde_json::to_value(&f.filter)?;
                v["id"] = f.id.into();
                Ok(v)
            })
            .collect::<Result<_>>()?;

        let live_lists: std::collections::HashSet<&str> =
            lists.iter().filter_map(|l| l["id"].as_str()).collect();
        let mut tag_stmt = self
            .conn
            .prepare("SELECT tag_id FROM task_tag WHERE task_id = ?1")?;
        let mut done_stmt = self.conn.prepare(
            "SELECT id, completed_at, occurrence_at FROM completion \
             WHERE task_id = ?1 ORDER BY completed_at, id",
        )?;

        let sql = format!("SELECT {TASK_COLUMNS} FROM task ORDER BY created_at, id");
        let mut tasks = Vec::new();
        for t in query_tasks(&self.conn, &sql, [])? {
            let mut task_tags: Vec<&str> = tag_stmt
                .query_map([&t.id], |r| r.get::<_, String>(0))?
                .filter_map(|r| r.ok())
                .filter_map(|id| tag_path.get(id.as_str()).copied())
                .collect();
            task_tags.sort_unstable();

            let reminders: Vec<Value> = self
                .reminders(&t.id)?
                .into_iter()
                .map(|r| match r.kind {
                    ReminderKind::Relative { offset_min } => {
                        json!({"id": r.id, "kind": "relative", "offset_min": offset_min})
                    }
                    ReminderKind::Absolute { at } => {
                        json!({"id": r.id, "kind": "absolute", "at": at, "time": iso(at)})
                    }
                })
                .collect();
            let checklist: Vec<Value> = self
                .checklist(&t.id)?
                .into_iter()
                .map(|c| json!({"id": c.id, "title": c.title, "done": c.done}))
                .collect();
            let completions: Vec<Value> = done_stmt
                .query_map([&t.id], |r| {
                    Ok(json!({
                        "id": r.get::<_, String>(0)?,
                        "completed_at": r.get::<_, i64>(1)?,
                        "occurrence_at": r.get::<_, Option<i64>>(2)?,
                    }))
                })?
                .collect::<rusqlite::Result<_>>()?;
            let repeat = t
                .repeat_rule
                .as_ref()
                .map(|rule| json!({"rule": rule, "mode": t.repeat_mode.as_str()}));

            tasks.push(json!({
                "id": t.id,
                "title": t.title,
                "notes": t.notes,
                "status": t.status.as_str(),
                "trashed": t.status == crate::Status::Deleted,
                "priority": t.priority,
                "list_id": t.list_id.as_ref().filter(|l| live_lists.contains(l.as_str())),
                "parent_id": t.parent_id,
                "tags": task_tags,
                "all_day": t.all_day,
                "tz": t.tz,
                "start_at": t.start_at,
                "start": readable(t.start_at, &t),
                "due_at": t.due_at,
                "due": readable(t.due_at, &t),
                "duration_min": t.duration_min,
                "repeat": repeat,
                "completions": completions,
                "reminders": reminders,
                "checklist": checklist,
                "in_calendar": t.in_calendar,
                "sort_key": t.sort_key,
                "created_at": t.created_at,
                "updated_at": t.updated_at,
                "completed_at": t.completed_at,
                "deleted_at": t.deleted_at,
            }));
        }

        Ok(json!({
            "format": "utre-export",
            "version": EXPORT_FORMAT_VERSION,
            "exported_at": Utc::now().to_rfc3339_opts(SecondsFormat::Secs, true),
            "schema": schema,
            "lists": lists,
            "tags": tags_json,
            "filters": filters,
            "tasks": tasks,
        }))
    }
}

#[cfg(test)]
mod tests {
    use serde_json::Value;

    use crate::{Filter, FilterRule, NewTask, ReminderKind, Repeat, RepeatMode, Schedule, Store};

    fn day(s: &str) -> i64 {
        crate::dates::floating_ms(s.parse().unwrap())
    }

    fn sample() -> Store {
        let s = Store::open_in_memory().unwrap();
        let home = s.create_list("Home").unwrap();
        s.set_list_style(&home, Some("#112233"), Some("🏠"))
            .unwrap();
        let clients = s.ensure_tag_path("work/clients").unwrap();
        let errand = s.ensure_tag_path("errand").unwrap();
        s.save_filter(&Filter {
            name: "Urgent".into(),
            icon: None,
            rule: FilterRule::All { all: vec![] },
            sort: vec![],
            group: None,
            show_completed: false,
        })
        .unwrap();

        let parent = s
            .create_task(&NewTask {
                title: "Plan trip".into(),
                notes: "line 1\nline 2".into(),
                list_id: Some(home.clone()),
                priority: 2,
                schedule: Schedule {
                    due_at: Some(day("2026-12-01")),
                    all_day: true,
                    ..Default::default()
                },
                tags: vec![clients.clone(), errand],
                ..Default::default()
            })
            .unwrap();
        s.add_checklist_item(&parent.id, "passport").unwrap();
        s.add_reminder(&parent.id, ReminderKind::Relative { offset_min: 60 })
            .unwrap();
        s.set_repeat(
            &parent.id,
            Some(&Repeat {
                rule: "FREQ=WEEKLY;BYDAY=MO".into(),
                mode: RepeatMode::Fixed,
            }),
        )
        .unwrap();
        s.complete_task(&parent.id).unwrap(); // a repeating task logs a completion

        s.create_task(&NewTask {
            title: "Book hotel".into(),
            parent_id: Some(parent.id.clone()),
            schedule: Schedule {
                start_at: Some(1_800_000_000_000),
                due_at: Some(1_800_003_600_000),
                tz: Some("Europe/Sofia".into()),
                duration_min: Some(60),
                ..Default::default()
            },
            ..Default::default()
        })
        .unwrap();
        let gone = s.add_task("Old thing").unwrap();
        s.trash_task(&gone.id).unwrap();
        s
    }

    #[test]
    fn shape_and_round_trip() {
        let s = sample();
        let text = s.export_json().unwrap();
        assert!(text.contains("\n  \"format\""), "two-space indent");
        let v: Value = serde_json::from_str(&text).unwrap();

        assert_eq!(v["format"], "utre-export");
        assert_eq!(v["version"], 1);
        assert!(v["schema"].as_i64().unwrap() >= 11);
        assert!(v["exported_at"].as_str().unwrap().ends_with('Z'));

        assert_eq!(v["lists"][0]["name"], "Home");
        assert_eq!(v["lists"][0]["color"], "#112233");
        let paths: Vec<_> = v["tags"]
            .as_array()
            .unwrap()
            .iter()
            .map(|t| t["path"].as_str().unwrap())
            .collect();
        assert!(paths.contains(&"work/clients") && paths.contains(&"work"));
        let clients = v["tags"]
            .as_array()
            .unwrap()
            .iter()
            .find(|t| t["path"] == "work/clients")
            .unwrap();
        assert!(clients["parent_id"].is_string());
        assert_eq!(v["filters"][0]["name"], "Urgent");
        assert!(v["filters"][0]["rule"].is_object());

        let tasks = v["tasks"].as_array().unwrap();
        assert_eq!(tasks.len(), 3, "trashed tasks are included");
        let trip = tasks.iter().find(|t| t["title"] == "Plan trip").unwrap();
        assert_eq!(trip["notes"], "line 1\nline 2");
        assert_eq!(trip["priority"], 2);
        assert_eq!(trip["tags"], serde_json::json!(["errand", "work/clients"]));
        assert_eq!(trip["list_id"], v["lists"][0]["id"]);
        assert_eq!(trip["repeat"]["rule"], "FREQ=WEEKLY;BYDAY=MO");
        assert_eq!(trip["repeat"]["mode"], "fixed");
        assert_eq!(trip["checklist"][0]["title"], "passport");
        assert_eq!(trip["reminders"][0]["offset_min"], 60);
        assert_eq!(trip["completions"].as_array().unwrap().len(), 1);
        assert_eq!(trip["all_day"], true);
        assert_eq!(trip["due"], "2026-12-07", "completing advanced the repeat");
        assert_eq!(trip["id"].as_str().unwrap().len(), 36, "full UUID");

        let hotel = tasks.iter().find(|t| t["title"] == "Book hotel").unwrap();
        assert_eq!(hotel["parent_id"], trip["id"]);
        assert_eq!(hotel["tz"], "Europe/Sofia");
        assert_eq!(hotel["duration_min"], 60);
        assert!(hotel["start"].as_str().unwrap().ends_with("+02:00"));
        assert!(hotel["repeat"].is_null());

        let old = tasks.iter().find(|t| t["title"] == "Old thing").unwrap();
        assert_eq!(old["trashed"], true);
        assert_eq!(old["status"], "deleted");
        assert!(old["deleted_at"].is_i64());
    }

    #[test]
    fn export_writes_nothing() {
        let s = sample();
        let ops = s.op_count().unwrap();
        let state = s.state_dump().unwrap();
        let version = s.version_vector().unwrap();
        let a = s.export_json().unwrap();
        let b = s.export_json().unwrap();
        assert_eq!(s.op_count().unwrap(), ops);
        assert_eq!(s.state_dump().unwrap(), state);
        assert_eq!(s.version_vector().unwrap(), version);
        // Only the timestamp may differ between two exports.
        let strip = |t: &str| {
            let mut v: Value = serde_json::from_str(t).unwrap();
            v["exported_at"] = Value::Null;
            v
        };
        assert_eq!(strip(&a), strip(&b));
        // Still writable afterwards (the snapshot transaction was closed).
        s.add_task("after").unwrap();
    }

    #[test]
    fn empty_database_exports() {
        let v: Value =
            serde_json::from_str(&Store::open_in_memory().unwrap().export_json().unwrap()).unwrap();
        assert_eq!(v["tasks"].as_array().unwrap().len(), 0);
    }
}
