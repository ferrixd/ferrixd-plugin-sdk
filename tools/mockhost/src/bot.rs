//! What `bot_commands` and `bot_workflow` accept (ABI 6), checked as ferrixd
//! does (`botcmds.rs` and `bottools.rs` there), with the same messages.
//!
//! ferrixd also checks a report against what the bot has reported before (such
//! as a step of a workflow that never started). That is not done here.

use std::collections::HashSet;

use serde::Deserialize;
use serde_json::Value;

/// Longest list of commands, as JSON.
pub(crate) const MAX_LIST_BYTES: usize = 24 * 1024;
/// Longest report about a workflow or a step, as JSON.
pub(crate) const MAX_REPORT_BYTES: usize = 32 * 1024;

const MAX_COMMANDS: usize = 64;
const MAX_OPTIONS: usize = 16;
const MAX_CHOICES: usize = 64;
const MAX_NAME: usize = 32;
const MAX_WORDS: usize = 200;
const MAX_VALUE_BYTES: usize = 1000;
const MAX_ID: usize = 64;

#[derive(PartialEq, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Context {
    Public,
    Private,
    Pm,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Kind {
    String,
    Int,
    Bool,
    User,
    Channel,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct OptionSpec {
    name: String,
    #[serde(rename = "type")]
    kind: Kind,
    #[serde(default, rename = "required")]
    _required: bool,
    #[serde(default)]
    description: String,
    #[serde(default)]
    choices: Vec<Value>,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Rank {
    Voice,
    Op,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Requires {
    #[serde(default, rename = "min-channel-rank")]
    min_channel_rank: Option<Rank>,
    #[serde(default, rename = "account")]
    _account: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Command {
    name: String,
    description: String,
    contexts: Vec<Context>,
    #[serde(default)]
    options: Vec<OptionSpec>,
    #[serde(default)]
    requires: Option<Requires>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct List {
    commands: Vec<Command>,
}

fn is_name(name: &str) -> bool {
    (1..=MAX_NAME).contains(&name.len())
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'-' | b'_'))
}

fn is_plain(text: &str) -> bool {
    text.chars().count() <= MAX_WORDS && !text.chars().any(char::is_control)
}

impl Kind {
    fn fits(self, value: &Value) -> bool {
        match self {
            Kind::String => value.as_str().is_some_and(|s| s.len() <= MAX_VALUE_BYTES),
            Kind::Int => value.is_i64(),
            Kind::Bool => value.is_boolean(),
            Kind::User | Kind::Channel => value.as_str().is_some_and(|s| {
                (1..=64).contains(&s.len())
                    && !s.starts_with(':')
                    && s.starts_with(['#', '&']) == matches!(self, Kind::Channel)
                    && !s.chars().any(|c| c.is_control() || matches!(c, ' ' | ','))
            }),
        }
    }
}

impl Command {
    fn check(&self) -> Result<(), String> {
        if self.description.is_empty() || !is_plain(&self.description) {
            return Err(format!(
                "needs a description of 1 to {MAX_WORDS} characters"
            ));
        }
        if self.contexts.is_empty() {
            return Err("needs a context".to_owned());
        }
        let ranked = self
            .requires
            .as_ref()
            .is_some_and(|r| r.min_channel_rank.is_some());
        if ranked && self.contexts.contains(&Context::Pm) {
            return Err("a command with min-channel-rank cannot have the context pm".to_owned());
        }
        if self.options.len() > MAX_OPTIONS {
            return Err(format!("has more than {MAX_OPTIONS} options"));
        }
        let mut names = HashSet::new();
        for option in &self.options {
            let name = &option.name;
            if !is_name(name) || !names.insert(name) {
                return Err(format!("{name:?} is no option name, or there twice"));
            }
            if !is_plain(&option.description) || option.choices.len() > MAX_CHOICES {
                return Err(format!(
                    "{name}: the description or the choices are too long"
                ));
            }
            for choice in &option.choices {
                if !option.kind.fits(choice) || !choice.as_str().is_none_or(is_plain) {
                    return Err(format!("{name}: a choice does not fit the type"));
                }
            }
        }
        Ok(())
    }
}

/// Check the argument of `bot_commands`.
pub(crate) fn check_commands(json: &str) -> Result<Value, String> {
    if json.len() > MAX_LIST_BYTES {
        return Err(format!("longer than {MAX_LIST_BYTES} bytes"));
    }
    let list: List = serde_json::from_str(json).map_err(|e| e.to_string())?;
    if list.commands.len() > MAX_COMMANDS {
        return Err(format!("more than {MAX_COMMANDS} commands"));
    }
    let mut names = HashSet::new();
    for command in &list.commands {
        let name = &command.name;
        if !is_name(name) || !names.insert(name) {
            return Err(format!(
                "{name:?} is no command name (a-z, 0-9, - and _, at most {MAX_NAME}), or there twice"
            ));
        }
        command.check().map_err(|e| format!("{name}: {e}"))?;
    }
    serde_json::from_str(json).map_err(|e| e.to_string())
}

#[derive(PartialEq, Deserialize)]
#[serde(rename_all = "kebab-case")]
enum State {
    Start,
    Reasoning,
    Running,
    PendingApproval,
    Complete,
    Failed,
    Cancelled,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Feature {
    Interactive,
    Reasoning,
    Approval,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "kebab-case")]
enum StepKind {
    Reasoning,
    ToolCall,
    ToolResult,
    Text,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Report {
    workflow: String,
    state: State,
    #[serde(default)]
    target: Option<String>,
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    trigger: Option<String>,
    #[serde(default, rename = "features")]
    _features: Vec<Feature>,
    #[serde(default)]
    step: Option<String>,
    #[serde(default, rename = "type")]
    kind: Option<StepKind>,
    #[serde(default)]
    tool: Option<String>,
    #[serde(default)]
    label: Option<String>,
    #[serde(default)]
    content: Option<Value>,
}

fn is_id(id: &str) -> bool {
    (1..=MAX_ID).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~' | b'+'))
}

impl Report {
    fn check(&self) -> Result<(), &'static str> {
        if !is_id(&self.workflow) || self.step.as_deref().is_some_and(|s| !is_id(s)) {
            return Err("an ID is 1 to 64 of a-z, A-Z, 0-9, -, _, ., ~ and +");
        }
        if [&self.name, &self.tool, &self.label]
            .into_iter()
            .flatten()
            .any(|t| !is_plain(t))
        {
            return Err("name, tool and label are at most 200 characters on one line");
        }
        if self.trigger.as_deref().is_some_and(|t| t.len() > 200) {
            return Err("trigger is no message ID");
        }
        if self
            .target
            .as_deref()
            .is_some_and(|t| !crate::valid_target(t))
        {
            return Err("invalid target");
        }
        if self.step.is_none() {
            if self.state == State::PendingApproval {
                return Err("only a step waits for approval");
            }
            if self.kind.is_some()
                || self.tool.is_some()
                || self.label.is_some()
                || self.content.is_some()
            {
                return Err("type, tool, label and content belong to a step");
            }
            if (self.state == State::Start) != self.target.is_some() {
                return Err("the start of a workflow has a target, and nothing else has one");
            }
            return Ok(());
        }
        if self.state == State::Reasoning {
            return Err("reasoning is a state of a workflow");
        }
        if self.target.is_some() || self.name.is_some() || self.trigger.is_some() {
            return Err("target, name and trigger belong to a workflow");
        }
        match (self.kind, &self.content) {
            (None, _) => Err("a step needs a type"),
            (Some(StepKind::ToolCall), _) if self.tool.is_none() => Err("a tool-call needs a tool"),
            (Some(StepKind::ToolCall), Some(Value::Object(_)) | None)
            | (
                Some(StepKind::Reasoning | StepKind::ToolResult | StepKind::Text),
                Some(Value::String(_)) | None,
            ) => Ok(()),
            (Some(StepKind::ToolCall), _) => Err("the content of a tool-call is an object"),
            _ => Err("the content of this step is a string"),
        }
    }
}

/// Check the argument of `bot_workflow`.
pub(crate) fn check_report(json: &str) -> Result<Value, String> {
    if json.len() > MAX_REPORT_BYTES {
        return Err(format!("longer than {MAX_REPORT_BYTES} bytes"));
    }
    let report: Report = serde_json::from_str(json).map_err(|e| e.to_string())?;
    report.check()?;
    serde_json::from_str(json).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn commands_are_checked_as_in_the_server() {
        // The example of the reference.
        let good = r#"{"commands":[{"name":"weather","description":"Look up the weather",
            "contexts":["public","private"],"options":[
            {"name":"city","type":"string","required":true,"description":"Which one?"},
            {"name":"unit","type":"string","choices":["celsius","kelvin"]}],
            "requires":{"account":true,"min-channel-rank":"op"}}]}"#;
        check_commands(good).unwrap();
        check_commands(r#"{"commands":[]}"#).unwrap();
        for (from, to, problem) in [
            ("weather\"", "Weather\"", "no command name"),
            ("\"public\",\"private\"", "", "needs a context"),
            ("\"private\"", "\"pm\"", "cannot have the context pm"),
            ("\"kelvin\"", "3", "does not fit the type"),
            ("\"op\"", "\"admin\"", "unknown variant"),
            ("\"account\"", "\"acount\"", "unknown field"),
            ("\"unit\"", "\"city\"", "there twice"),
            ("Look up the weather", "", "needs a description"),
        ] {
            let error = check_commands(&good.replacen(from, to, 1)).unwrap_err();
            assert!(error.contains(problem), "{from} -> {to}: {error}");
        }
        assert!(check_commands(&" ".repeat(MAX_LIST_BYTES + 1)).is_err());
    }

    #[test]
    fn reports_are_checked_as_in_the_server() {
        for good in [
            r##"{"workflow":"w1","state":"start","target":"#help","name":"Looking it up","trigger":"m1","features":["interactive","approval"]}"##,
            r#"{"workflow":"w1","step":"s1","type":"tool-call","state":"pending-approval","tool":"shell","label":"Restart","content":{"cmd":"restart"}}"#,
            r#"{"workflow":"w1","step":"s1","type":"text","state":"complete","content":"done"}"#,
            r#"{"workflow":"w1","state":"cancelled"}"#,
        ] {
            check_report(good).unwrap();
        }
        for (bad, problem) in [
            (r#"{"workflow":"w 1","state":"complete"}"#, "an ID is"),
            (r#"{"workflow":"w1","state":"start"}"#, "has a target"),
            (
                r#"{"workflow":"w1","state":"start","target":"a b"}"#,
                "invalid target",
            ),
            (r#"{"workflow":"w1","state":"done"}"#, "unknown variant"),
            (
                r#"{"workflow":"w1","step":"s1","state":"running"}"#,
                "needs a type",
            ),
            (
                r#"{"workflow":"w1","step":"s1","state":"running","type":"tool-call"}"#,
                "needs a tool",
            ),
            (
                r#"{"workflow":"w1","step":"s1","state":"running","type":"text","content":{}}"#,
                "is a string",
            ),
        ] {
            let error = check_report(bad).unwrap_err();
            assert!(error.contains(problem), "{bad}: {error}");
        }
    }
}
