module MHL
  module Dynamic

    # Detects changes in the objective function by re-evaluating a few
    # "sentinel" solutions (typically, the best solutions found for the
    # previous environment) and comparing their new and old fitness values
    # [MORRISON04, NGUYEN12].
    class ChangeDetector
      Result = Struct.new(:changed, :magnitude, :fitness) do
        alias_method :changed?, :changed
      end

      # tolerance is the relative fitness variation above which a change is
      # reported
      def initialize(tolerance: 1e-3)
        @tolerance = tolerance.to_f
      end

      # sentinels: array of [solution, old_fitness] pairs. func: the (new)
      # objective function. Returns a Result whose magnitude is the mean
      # relative variation of the sentinels' fitness and whose fitness is the
      # array of their new fitness values.
      def detect(func, sentinels)
        return Result.new(true, Float::INFINITY, []) if sentinels.nil? or sentinels.empty?

        new_fitness = sentinels.map {|solution,_| func.call(solution) }
        variations = sentinels.zip(new_fitness).map do |(_,old),new|
          scale = [old.abs, new.abs, 1e-12].max
          (new - old).abs / scale
        end
        magnitude = variations.sum / variations.size
        Result.new(magnitude > @tolerance, magnitude, new_fitness)
      end
    end

  end
end
