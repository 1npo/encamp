#!/usr/bin/env bats

load 'test_helper'

setup() {
    setup_mock_env
    make_mock_cmd "git" 0 'if [ "$1" = clone ]; then mkdir -p "${3}/.git"; fi'
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    SKILLS_DIR="${TEST_HOME}/.agents/skills"
    CLAUDE_SKILLS_LINK="${TEST_HOME}/.claude/skills"
}

teardown() {
    teardown_mock_env
}

@test "install_skills clones the repo and links ~/.claude/skills" {
    run install_skills
    [ "$status" -eq 0 ]
    assert_mock_called "git" "clone"
    [ "$(readlink "${CLAUDE_SKILLS_LINK}")" = "${SKILLS_DIR}" ]
}

@test "install_skills pulls when the clone already exists" {
    mkdir -p "${SKILLS_DIR}/.git"
    run install_skills
    [ "$status" -eq 0 ]
    assert_mock_called "git" "pull"
}

@test "install_skills refuses to replace a real ~/.claude/skills directory" {
    mkdir -p "${CLAUDE_SKILLS_LINK}"
    run install_skills
    [ "$status" -eq 1 ]
    [ ! -L "${CLAUDE_SKILLS_LINK}" ]
}

@test "install_skills is idempotent" {
    install_skills
    run install_skills
    [ "$status" -eq 0 ]
    [ "$(readlink "${CLAUDE_SKILLS_LINK}")" = "${SKILLS_DIR}" ]
}
