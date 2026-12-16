# frozen_string_literal: true

# The battle balance run in the browser version: no process of its own and
# no thread, so the run is done in this VM a few pieces at a time
# (BalanceSim.steps: one group of monsters, or one place of a streak), each
# time the page asks how it goes (GET /api/balance/job, every 0.3 s while it
# runs) and once when it starts. A piece seeds the random numbers itself, so
# the same seed gives the same table here every time (not the same as
# CRuby's: another VM's random numbers). The answers keep their shape
# (Balance#status).
require_relative "../lib/balance"
require_relative "../lib/balance_sim"

module RpgEditor
  module BalanceInVm
    SLICE_S = 0.25 # pieces run until this has passed, then the answer goes

    def status(from = 0)
      advance
      super
    end

    # No process to end: the pieces left are dropped.
    def stop
      j = @job
      return status unless j

      j[:lock].synchronize do
        if j[:state] == "running"
          j[:state] = "stopped"
          j[:ended] = now
          j[:work] = []
        end
      end
      status
    end

    private

    def spawn(job)
      BalanceSim.load_engine(app)
      total, work = BalanceSim.steps(app, job)
      j = { id: Time.now.strftime("%H%M%S%L"), pid: nil, state: "running", rows: [], total: total, error: nil,
            seed: job["seed"], runs: job["runs"], policy: job["policy"], streak: job["streak"], streaks: [],
            regions: job["regions"], started: now, ended: nil, lock: Mutex.new, work: work }
      @job = j
      advance
      j
    rescue StandardError, ScriptError => e
      { id: Time.now.strftime("%H%M%S%L"), pid: nil, state: "error", rows: [], total: 0, error: "#{e.class}: #{e.message}",
        seed: job["seed"], runs: job["runs"], policy: job["policy"], streak: job["streak"], streaks: [],
        regions: job["regions"], started: now, ended: now, lock: Mutex.new, work: [] }
    end

    def advance
      j = @job
      return unless j && j[:state] == "running" && j[:work]

      t0 = now
      while (w = j[:work].shift)
        d = w.call
        if d[:row] then j[:rows] << JSON.parse(JSON.generate(d[:row]))
        elsif d[:streak] then j[:streaks] << JSON.parse(JSON.generate(d[:streak]))
        end
        break if now - t0 > SLICE_S
      end
      return unless j[:work].empty?

      j[:state] = "done"
      j[:ended] = now
    end
  end

  Balance.prepend(BalanceInVm)
end
