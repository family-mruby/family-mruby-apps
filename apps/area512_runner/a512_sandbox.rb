# AREA512: the Sandbox methods AREA512 adds to picoruby's. Read by the core
# (area512.rb) on the first call to one. AREA512 keeps compiled code in
# memory between runs; here a file is compiled again each time, so the
# methods that release kept code have nothing to release. free_parser
# itself is picoruby's (NotImplementedError on some machines, as there).

Sandbox.__send__(:remove_method, :method_missing)

class Sandbox
  # AREA512 lets an app set the error (attr_accessor); this machine's
  # Sandbox#error is the task's. Taken, and given back by error until the
  # task raises one of its own.
  def error=(e)
    @a512_error = e
  end

  def area512_exception_message
    e = error || @a512_error
    e ? e.message : nil
  end

  # Run each file main.manifest (manifest_path, AREA512's path) lists, from
  # directory, in this sandbox; .mrb is read as .rb (compiled files are not
  # carried). join: wait for each.
  def load_manifest(directory, manifest_path, join: true)
    mf = Area512.path(manifest_path)
    return nil unless Area512.exist?(mf)
    dir = Area512.path(directory)
    names = Area512.read(mf).split("\n")
    i = 0
    while i < names.size
      n = names[i].strip
      i += 1
      next if n.empty? || n.start_with?("#")
      n = n[0, n.length - 4] + ".rb" if n.end_with?(".mrb")
      return false unless area512_prepare_task_for_run(dir + "/" + n)
      execute
      wait(timeout: nil) if join
    end
    true
  end

  # Compile a file (.rb; .mrb read as .rb) to run with execute.
  def area512_prepare_task_for_run(path)
    p = Area512.path(path)
    p = p[0, p.length - 4] + ".rb" if p.end_with?(".mrb")
    return false unless Area512.exist?(p)
    compile(Area512.read(p), filename: p)
  end

  def area512_release_kept_code
    nil
  end

  def area512_release_mrc_irep
    _a512_free_parser
  end

  def cleanup
    terminate
    _a512_free_parser
  end

  # free_parser is not there on every machine (NotImplementedError); the
  # compiler's memory then goes with the sandbox.
  def _a512_free_parser
    free_parser
    nil
  rescue NotImplementedError
    nil
  end
end
