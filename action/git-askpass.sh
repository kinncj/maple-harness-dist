#!/usr/bin/env bash
# Answers git's question for the pull request's commits when Maple fetches one the checkout lacks (a private
# repository's included), with the job's token: only after Maple's checks, and only for that fetch.
case "${1:-}" in
  Username*) printf '%s\n' x-access-token ;;
  *) printf '%s\n' "${GH_TOKEN:-}" ;;
esac
