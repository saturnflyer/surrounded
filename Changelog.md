# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/)
and this project adheres to [Semantic Versioning](http://semver.org/).

## [1.2.0] - 2026-12-26

### Added

- Surrounded::Visualization.describe tells a template about the roles, role methods, triggers, and messages between roles of a context class. Require surrounded/visualization to use it. (f589536)
- Surrounded::Visualization.cast tells a template which object plays each role in a context. (ba24930)
- Surrounded::Visualization.record runs a trigger and tells a template each role method called, what was left on the players, and how the run ended. (48cbcd3)
- Surrounded::Visualization::Markdown writes a context and its runs as Markdown. (edc6c5d)
- Surrounded::Visualization::Svg draws a context, its roles, their players, and the messages between roles. (baaecd1)
- Surrounded::Visualization::Html writes a page where players are dragged into roles and the recorded runs are played back. (f29a17b)

### Changed

- Triggers and messages between role players run in about half the time or less. (320cb82)
- Creating a context object takes about half the time. (6404bd5)

### Fixed

- Guarded triggers and triggers run from other triggers keep wrapper and interface behaviors applied until the outermost trigger finishes. (46205ec)
- Context classes without a name may use protect_triggers. (bcdc098)
- Objects playing an interface role no longer keep the context, or access to its other roles, after a trigger finishes. (d189aaf)
- Interface methods may be operators or have names ending with a question mark or an exclamation point. (d189aaf)
- role_player? is true for each role player when some of them are equal to each other. (399d69d)
- Contexts use the container or role map given to role_mapper_class even when other contexts already use the default. (907d854)
- Role map containers do not need to define ItemNotPresent. (907d854)
- Contexts may use initializer_arguments in their own role_map method. (22b1cfd)

## [1.1.2] - 2026-06-24

### Fixed

- Roles applied through a wrapper, such as an interface, can reach the other roles in their context. (c1d41a6)
