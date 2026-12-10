module MHL
  # A fixed-length string of bits, the genotype of BitstringGenotypeSpace.
  #
  # It replaces the BitString class of the bitstring gem, with the same
  # semantics for the methods that target functions typically use: bit 0 is
  # the least significant bit, i.e., the last character of to_s; [] returns 0
  # or 1; each yields the bits from bit 0 upwards; population(1) counts the
  # ones.
  class BitString
    include Enumerable

    # directions for mask, as in the bitstring gem
    LOW_END  = :low
    HIGH_END = :high

    attr_reader :length
    alias size length

    # value: a string of '0' and '1' (most significant bit first), or a
    # non-negative Integer. length: the number of bits (by default, the length
    # of the string, or the bits needed by the integer).
    def initialize(value = 0, length = nil)
      case value
      when String
        unless value.match?(/\A[01]*\z/)
          raise ArgumentError, "Invalid bit string: #{value.inspect}"
        end
        @length = length || value.length
        @value  = value.empty? ? 0 : value.to_i(2)
      when Integer
        raise ArgumentError, 'Bit string value must be non-negative!' if value.negative?
        @length = length || [value.bit_length, 1].max
        @value  = value
      else
        raise ArgumentError, "Cannot make a bit string from #{value.class}"
      end
      raise ArgumentError, 'Bit string length must be non-negative!' if @length.negative?
      @value &= full_mask
    end

    def to_i
      @value
    end

    # the bits, most significant first
    def to_s
      @length.zero? ? '' : @value.to_s(2).rjust(@length, '0')
    end

    def inspect
      "#<#{self.class.name} #{to_s}>"
    end

    # bit i (0 is the least significant bit), or the bit string of a range of
    # bits
    def [](index, count = nil)
      if index.is_a?(Range) || count
        bits = count ? (index...(index + count)) : index
        first, last = bits.begin || 0, bits.end || (@length - 1)
        last -= 1 if bits.exclude_end?
        first = check_index(first)
        last = check_index(last)
        return self.class.new(0, 0) if last < first
        self.class.new((@value >> first) & ((1 << (last - first + 1)) - 1), last - first + 1)
      else
        @value[check_index(index)]
      end
    end

    # sets bit i to bit (0 or 1, also as the strings '0' and '1')
    def []=(index, bit)
      index = check_index(index)
      case bit
      when 0, '0', false then @value &= ~(1 << index)
      when 1, '1', true  then @value |= (1 << index)
      else raise ArgumentError, "Invalid bit: #{bit.inspect}"
      end
    end

    # yields the bits from bit 0 upwards
    def each
      return to_enum(:each) { @length } unless block_given?

      @length.times { |i| yield @value[i] }
      self
    end

    # number of bits with the given value (0 or 1)
    def population(bit)
      ones = @value.digits(2).count(1)
      bit.to_i == 1 ? ones : @length - ones
    end

    def &(other)
      self.class.new(@value & other.to_i, @length)
    end

    def |(other)
      self.class.new(@value | other.to_i, @length)
    end

    def ^(other)
      self.class.new(@value ^ other.to_i, @length)
    end

    def ~
      self.class.new(~@value & full_mask, @length)
    end

    # an Integer with the given number of ones at the low or high end (as in
    # the bitstring gem)
    def mask(bits = @length, direction = HIGH_END)
      unless [LOW_END, HIGH_END].include?(direction)
        raise ArgumentError, "Invalid direction: #{direction.inspect}"
      end
      bits = bits.clamp(0, @length)
      ones = (1 << bits) - 1
      direction == HIGH_END ? ones << (@length - bits) : ones
    end

    # equal to bit strings (of this class or of the bitstring gem) with the
    # same bits and length
    def ==(other)
      other.respond_to?(:to_i) && other.respond_to?(:length) && !other.is_a?(String) &&
        !other.is_a?(Numeric) && other.length == @length && other.to_i == @value
    end

    def eql?(other)
      other.is_a?(BitString) && self == other
    end

    def hash
      [self.class, @value, @length].hash
    end

    private

    def full_mask
      (1 << @length) - 1
    end

    def check_index(index)
      i = index.to_i
      i += @length if i.negative?
      raise IndexError, "Bit #{index} out of range (length #{@length})" unless i >= 0 && i < @length
      i
    end
  end
end
