module MHL
  module Dynamic

    # Wraps the objective function of the problem at time t so that it also
    # accounts for the cost of moving from the solution adopted at time t-1 to
    # the candidate solution, following the dynamic placement model of
    # [AGOSTINI25] (D. Agostini, T. A. de Queiroz, M. Iori, R. Lancellotti, "A
    # comparison of static and dynamic micro-service placement strategies for
    # edge computing"). There, the objective of the dynamic problem is
    #
    #   P_dyn(t) = sum_e (W_y+ y+_e(t) + W_y- y-_e(t))
    #            + sum_{m,e} W_x (x-_{m,e}(t) + x+_{m,e}(t))
    #            + W_p sum_e P_e(t)
    #
    # i.e., a weighted sum of power-ups, power-downs and migrations with
    # respect to the previous deployment, plus the operating cost (power) of
    # the new deployment, with W_p > W_y+ > W_y- > W_x.
    #
    # This class is problem independent: the base objective (returning the
    # value to maximize, according to the MHL convention, typically the
    # opposite of the W_p-weighted operating cost plus constraint penalties)
    # and a function counting the reconfiguration operations between two
    # solutions are provided by the user. The penalty is the weighted sum of
    # the counted operations.
    class ReconfigurationAwareObjective
      attr_reader :weights
      attr_accessor :previous

      # base: callable(solution) -> value to maximize
      # reconfiguration: callable(previous, solution) -> Hash{op => count}
      # weights: Hash{op => weight} (operations without weight are ignored)
      # previous: the solution adopted in the previous time slot (nil: no
      #           reconfiguration cost, as in the static problem)
      def initialize(base:, reconfiguration:, weights:, previous: nil)
        @base = base
        @reconfiguration = reconfiguration
        @weights = weights.transform_values(&:to_f).freeze
        @previous = previous
      end

      def call(solution)
        @base.call(solution) - penalty(solution)
      end

      def penalty(solution)
        breakdown(solution).sum {|op,count| @weights.fetch(op, 0.0) * count }
      end

      # the reconfiguration operations needed to move from the previous
      # solution to the given one
      def breakdown(solution)
        return {} if @previous.nil?

        @reconfiguration.call(@previous, solution)
      end
    end

  end
end
