#!/usr/bin/env bash

# Keep the existing shortcut. Project setup belongs to each repository.
gh_clone_all.sh coderabbitai "$HOME/Work"
clone_status=$?
pull_all.sh "$HOME/Work/coderabbitai"
pull_status=$?
(( clone_status == 0 && pull_status == 0 ))
