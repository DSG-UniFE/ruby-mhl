module MHL
  module Dynamic

    # Explicit memory for dynamic optimization [BRANKE99]: stores good
    # solutions found in past environments together with a numeric descriptor
    # of the environment (e.g., the vector of request rates of a workload) and
    # recalls the solutions found in the environments most similar to the
    # current one. It is particularly effective when environments recur (e.g.,
    # daily or per-shift workload patterns).
    class SolutionMemory
      Entry = Struct.new(:solution, :fitness, :environment)

      attr_reader :capacity

      def initialize(capacity: 20)
        raise ArgumentError, 'capacity must be positive' unless capacity.to_i > 0
        @capacity = capacity.to_i
        @entries = []
      end

      def size
        @entries.size
      end

      def empty?
        @entries.empty?
      end

      # stores a solution; when the memory is full, the new entry replaces the
      # one with the most similar environment (a common replacement strategy
      # that preserves diversity in the memory)
      def store(solution, fitness:, environment:)
        entry = Entry.new(solution.dup.freeze, fitness, environment.map(&:to_f).freeze)
        if @entries.size < @capacity
          @entries << entry
        else
          closest = @entries.each_index.min_by {|i| distance(@entries[i].environment, entry.environment) }
          @entries[closest] = entry
        end
        self
      end

      # returns up to k solutions, sorted by increasing distance between their
      # environment and the given one
      def recall(environment, k = 1)
        env = environment.map(&:to_f)
        @entries.min_by(k) {|e| distance(e.environment, env) }.map(&:solution)
      end

      private

        # relative euclidean distance between environment descriptors
        def distance(a, b)
          return Float::INFINITY unless a.size == b.size

          num = a.zip(b).sum {|x,y| (x - y) ** 2 }
          den = a.sum {|x| x ** 2 } + b.sum {|y| y ** 2 }
          den.zero? ? 0.0 : Math.sqrt(num / den)
        end
    end

  end
end
