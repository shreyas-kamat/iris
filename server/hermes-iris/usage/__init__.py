"""Usage alerts: a sampler reads provider usage every few minutes, forecasts when a window runs out, and appends
``usage`` events to the push outbox. ``forecast`` holds the pure rules; nothing here logs content or credentials.
"""
