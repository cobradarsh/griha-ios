#!/bin/bash
# Prints every SF Symbol name the app's sources use (strings like "bolt.fill"), one per line.
# The app's self-test checks each one exists on the iOS version it runs on.
cd "$(dirname "$0")/.."
grep -ohE '"[a-z][a-z0-9]*(\.[a-z0-9]+)+"' App/Sources/*.swift App/Core/*.swift \
    | tr -d '"' \
    | grep -vE '\.(json|jpg|jpeg|png|pdf|zip|txt|log|swift)$' \
    | grep -vE '^(com|group|en|griha)\.' \
    | sort -u
