# A test tagged `:docker` builds images and starts containers on the machine:
# it runs only when asked for, with `mix test --only docker`.
ExUnit.start(exclude: [:docker])
