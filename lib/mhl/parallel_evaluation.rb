module MHL
  # Evaluates the members of a population in separate processes (fork), so
  # that CPU-bound objective functions run in parallel despite the GVL.
  #
  # Each member without :objectives is evaluated in its own child process,
  # with at most `processes` children running at the same time: a new child
  # starts as soon as one finishes, which balances evaluations of very
  # different duration. The child sends its result back through a pipe
  # (Marshal) and exits with exit!, so at_exit handlers of the parent do not
  # run in it.
  #
  # The objective function must be fork safe and must not rely on side
  # effects in the parent: whatever it changes in memory is lost when the
  # child exits; only its return value comes back. Results are assigned in
  # the original order, and an exception raised by the objective function is
  # raised again in the parent (ChildError, with the original class, message
  # and backtrace).
  #
  # Random numbers drawn by the solver stay in the parent, so with a seeded
  # solver and a deterministic objective function the result is the same as
  # with the sequential evaluation.
  module ParallelEvaluation
    class ChildError < StandardError; end

    def self.available?
      Process.respond_to?(:fork)
    end

    def self.call(population, func, processes)
      raise ArgumentError, 'processes must be a positive integer' unless processes.to_i > 0
      raise NotImplementedError, 'fork is not available on this platform' unless available?

      queue = population.each_index.reject { |i| population[i][:objectives] }
      running = {} # reader => [pid, index, buffer]

      until queue.empty? && running.empty?
        while running.size < processes && !queue.empty?
          i = queue.shift
          reader, writer = IO.pipe
          pid = fork do
            reader.close
            running.each_key(&:close)
            payload = begin
              [:ok, func.call(population[i][:variables])]
            rescue Exception => e # rubocop:disable Lint/RescueException
              [:error, e.class.name, e.message, e.backtrace]
            end
            writer.binmode
            writer.write(Marshal.dump(payload))
            writer.close
            exit!(0)
          end
          writer.close
          reader.binmode
          running[reader] = [pid, i, +'']
        end

        ready, = IO.select(running.keys)
        ready.each do |reader|
          pid, i, buffer = running[reader]
          begin
            buffer << reader.read_nonblock(65_536)
          rescue IO::WaitReadable
            next
          rescue EOFError
            reader.close
            running.delete(reader)
            _, status = Process.waitpid2(pid)
            population[i][:objectives] = decode(buffer, status, i)
          end
        end
      end
    end

    def self.decode(buffer, status, index)
      if buffer.empty?
        raise ChildError, "evaluation of member #{index} produced no result (#{status.inspect})"
      end

      kind, *rest = Marshal.load(buffer) # rubocop:disable Security/MarshalLoad
      return rest.first if kind == :ok

      klass, message, backtrace = rest
      err = ChildError.new("evaluation of member #{index} raised #{klass}: #{message}")
      err.set_backtrace(backtrace) if backtrace
      raise err
    end
  end
end
