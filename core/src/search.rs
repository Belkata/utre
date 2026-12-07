//! Search over all tasks by title (plan/14 "Search").
//!
//! Uses the FTS5 table `task_fts` (columns `title`, `notes`) with a column filter, so
//! only titles match today. Matching notes later means changing [`SEARCH_COLUMNS`].

use crate::task::{TASK_COLUMNS, query_tasks};
use crate::{Result, Store, Task};

/// FTS5 column filter: the columns a search looks in. Add `notes` here to match notes too.
const SEARCH_COLUMNS: &str = "title";

/// Each whitespace word must appear as a word prefix (`buy mil` matches "Buy milk").
/// Words are quoted, so FTS syntax in the query is literal. `None` for an empty query.
fn match_expr(query: &str) -> Option<String> {
    let words: Vec<String> = query
        .split_whitespace()
        .map(|w| format!("\"{}\"*", w.replace('"', "\"\"")))
        .collect();
    (!words.is_empty()).then(|| format!("{SEARCH_COLUMNS} : ({})", words.join(" ")))
}

impl Store {
    /// Open and done tasks (not Trash) whose title matches `query`, at most `limit`:
    /// open ones first (due date, nulls last, then priority, then newest), then done
    /// ones, most recently completed first. An empty query finds nothing.
    pub fn search_tasks(&self, query: &str, limit: usize) -> Result<Vec<Task>> {
        let Some(expr) = match_expr(query) else {
            return Ok(Vec::new());
        };
        let sql = format!(
            "SELECT {TASK_COLUMNS} FROM task \
             WHERE task.status IN ('open', 'done') \
               AND task.rowid IN (SELECT rowid FROM task_fts WHERE task_fts MATCH ?1) \
             ORDER BY (task.status = 'done'), \
                      CASE WHEN task.status = 'open' THEN task.due_at IS NULL END, \
                      CASE WHEN task.status = 'open' THEN task.due_at END, \
                      CASE WHEN task.status = 'open' THEN -task.priority END, \
                      CASE WHEN task.status = 'done' THEN -coalesce(task.completed_at, 0) END, \
                      task.created_at DESC, task.id DESC \
             LIMIT ?2"
        );
        query_tasks(&self.conn, &sql, rusqlite::params![expr, limit as i64])
    }
}

#[cfg(test)]
mod tests {
    use crate::Store;

    fn found(s: &Store, q: &str) -> Vec<String> {
        s.search_tasks(q, 50)
            .unwrap()
            .into_iter()
            .map(|t| t.title)
            .collect()
    }

    #[test]
    fn prefix_and_multi_word() {
        let s = Store::open_in_memory().unwrap();
        s.add_task("Buy milk").unwrap();
        s.add_task("Call mum").unwrap();
        assert_eq!(found(&s, "mil"), ["Buy milk"]);
        assert_eq!(found(&s, "buy mil"), ["Buy milk"]);
        assert_eq!(found(&s, "milk buy"), ["Buy milk"]);
        assert!(found(&s, "ilk").is_empty());
        assert!(found(&s, "buy mum").is_empty());
    }

    #[test]
    fn empty_query_finds_nothing() {
        let s = Store::open_in_memory().unwrap();
        s.add_task("a").unwrap();
        assert!(found(&s, "").is_empty());
        assert!(found(&s, "  \t ").is_empty());
    }

    #[test]
    fn notes_are_not_matched() {
        let s = Store::open_in_memory().unwrap();
        let t = s.add_task("Plain title").unwrap();
        s.set_notes(&t.id, "secret passport").unwrap();
        assert!(found(&s, "passport").is_empty());
        assert_eq!(found(&s, "plain"), ["Plain title"]);
    }

    #[test]
    fn trashed_excluded_done_after_open() {
        let s = Store::open_in_memory().unwrap();
        let done = s.add_task("milk done").unwrap();
        let trashed = s.add_task("milk trashed").unwrap();
        s.add_task("milk open").unwrap();
        s.complete_task(&done.id).unwrap();
        s.trash_task(&trashed.id).unwrap();
        assert_eq!(found(&s, "milk"), ["milk open", "milk done"]);
    }

    #[test]
    fn limit_applies() {
        let s = Store::open_in_memory().unwrap();
        for i in 0..5 {
            s.add_task(&format!("task {i}")).unwrap();
        }
        assert_eq!(s.search_tasks("task", 2).unwrap().len(), 2);
    }

    #[test]
    fn cyrillic_is_case_insensitive() {
        let s = Store::open_in_memory().unwrap();
        s.add_task("Купи мляко").unwrap();
        assert_eq!(found(&s, "куп"), ["Купи мляко"]);
        assert_eq!(found(&s, "МЛЯ"), ["Купи мляко"]);
    }

    #[test]
    fn quotes_and_syntax_do_not_error() {
        let s = Store::open_in_memory().unwrap();
        s.add_task("say \"hi\" now").unwrap();
        for q in ["\"", "\"hi", "a OR", "title:", "(", "*", "NOT x", "a\"b"] {
            s.search_tasks(q, 10).unwrap();
        }
        assert_eq!(found(&s, "\"hi\""), ["say \"hi\" now"]);
    }
}
