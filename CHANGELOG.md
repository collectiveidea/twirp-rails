## [Unreleased]

- An app can now override or translate the message that refuses a request body over the limit. Set `twirp.rails.request_body_too_large` in its locale files. The default message is unchanged.

## [1.6.0] - 2026-12-09

- Add `config.twirp.max_request_body_bytes` to refuse a request body over a limit with Twirp's `malformed` error before Twirp reads it. The limit is off by default, as in Twirp. gRPC's default limit is 4 MiB.

## [1.5.0] - 2026-10-13

- rescue_from now handles exceptions raised in before/around/after_action callbacks. When the action raises, after_action callbacks no longer run, matching controllers.
- rescue_from handlers that match an exception's cause now return the handler's result instead of the cause.

## [1.4.0] - 2025-01-28

- Fix middleware to not apply where it isn't expected. 

## [1.3.0] - 2025-01-20

- Add some logging.

## [1.2.0] - 2024-10-04

- Support rescue_from in handlers.

## [1.1.0] - 2024-09-12

- Respect package namespace when looking for handlers.

## [0.1.0] - 2022-12-23

- Initial release
