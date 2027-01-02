# Repository Guidelines

## Project Structure

This repository provisions Proxmox LXC infrastructure using Cinc/Chef recipes and Ansible roles. Shared configuration lives in `config/` (recipes, libraries, attributes, and templates); baseline Ansible roles are in `base/`; reusable container definitions are in `libs/<name>/`; lifecycle tasks are in `tasks/`; and local Docker development is driven by `local/`. Reference material is in `docs/`. Several `libs/` entries are Git submodules: clone with `git clone --recurse-submodules` and check their status before changing them.

## Build and Development

- `bundle install` installs the Ruby/Chef dependencies declared by the root `Gemfile`.
- `./local/run.sh` builds and starts the local Docker environment for the config container. It requires Docker and may use local Proxmox settings.
- `./local/run.sh broker` (replace `broker` with a library name) runs a library in the local container; `./local/run.sh --help` lists options.
- `docker build --build-arg TARGETARCH=amd64 -t proxmox-gitops -f local/Dockerfile .` builds the development image directly.

The GitHub Actions workflow at `.github/workflows/build.yml` builds the image and exercises bootstrap, deployment, and idempotency paths. Review it when changing provisioning behavior; there is no separate unit-test suite documented here.

## Style and Configuration

Follow nearby Ruby recipe and Ansible YAML conventions. Keep shared behavior in `config/libraries/` and use those abstractions rather than duplicating primitive resources. New container libraries should follow the layout in `.github/CONTRIBUTING.md`, including a root `container.env` and `recipes/default.rb` where applicable. Keep environment-specific settings in the existing `globals*.json` and `container*.env` patterns. Never commit credentials or machine-specific overrides; local override files are intended to remain ignored.

## Changes and Pull Requests

Branch from `develop` and target pull requests at `develop`; `main` is for stable releases. Keep changes focused, summarize the behavior and motivation, and link relevant issues. For infrastructure changes, describe the affected library or deployment stage and include environment details or logs for bug fixes. Run the affected local workflow and check that repeated configuration runs are idempotent. Existing history uses concise subjects, sometimes with conventional prefixes such as `feat:`; use a short, descriptive commit subject.
