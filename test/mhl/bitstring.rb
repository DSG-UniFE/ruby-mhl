# MHL::BitString replaces the BitString class of the bitstring gem, with the
# same semantics: bit 0 is the least significant bit (the last character of
# to_s).
describe MHL::BitString do
  let(:bits) { MHL::BitString.new('0110') }

  it 'should be created from a string or an integer' do
    expect(bits.to_s).to be == '0110'
    expect(bits.to_i).to be == 6
    expect(bits.length).to be == 4
    expect(MHL::BitString.new(6, 4).to_s).to be == '0110'
    expect(MHL::BitString.new(6).to_s).to be == '110'
    expect(MHL::BitString.new(0).to_s).to be == '0'
    expect(MHL::BitString.new('').length).to be == 0
  end

  it 'should keep only the bits that fit in its length' do
    expect(MHL::BitString.new(0b11010, 3).to_s).to be == '010'
  end

  it 'should reject invalid values' do
    expect { MHL::BitString.new('0120') }.to raise_exception(ArgumentError)
    expect { MHL::BitString.new(-1) }.to raise_exception(ArgumentError)
    expect { MHL::BitString.new(1.5) }.to raise_exception(ArgumentError)
  end

  it 'should index the bits from the least significant one' do
    expect([bits[0], bits[1], bits[2], bits[3]]).to be == [0, 1, 1, 0]
    expect(bits[-1]).to be == 0
    expect(bits[1..2].to_s).to be == '11'
    expect(bits[0, 2].to_s).to be == '10'
    expect { bits[4] }.to raise_exception(IndexError)
  end

  it 'should set bits' do
    b = bits.dup
    b[0] = 1
    b[1] = '0'
    expect(b.to_s).to be == '0101'
    expect(bits.to_s).to be == '0110'
    expect { b[0] = 2 }.to raise_exception(ArgumentError)
    expect { b[4] = 1 }.to raise_exception(IndexError)
  end

  it 'should enumerate the bits from the least significant one' do
    expect(bits.to_a).to be == [0, 1, 1, 0]
    expect(bits.each.size).to be == 4
    expect(bits.count(1)).to be == 2
  end

  it 'should count the bits with a given value' do
    expect(bits.population(1)).to be == 2
    expect(bits.population(0)).to be == 2
    expect(MHL::BitString.new('0001').population(0)).to be == 3
  end

  it 'should support bitwise operators' do
    expect((bits & 0b0011).to_s).to be == '0010'
    expect((bits | MHL::BitString.new('1000')).to_s).to be == '1110'
    expect((bits ^ 0b1111).to_s).to be == '1001'
    expect((~bits).to_s).to be == '1001'
  end

  it 'should build masks at the low or high end' do
    expect(bits.mask(1, MHL::BitString::LOW_END)).to be == 0b0001
    expect(bits.mask(3, MHL::BitString::LOW_END)).to be == 0b0111
    expect(bits.mask(1, MHL::BitString::HIGH_END)).to be == 0b1000
    expect(bits.mask(3)).to be == 0b1110
  end

  it 'should compare by bits and length' do
    expect(bits).to be == MHL::BitString.new(6, 4)
    expect(bits).not.to be == MHL::BitString.new(6, 5)
    expect(bits).not.to be == '0110'
    expect(bits).not.to be == 6
    expect(bits.eql?(MHL::BitString.new('0110'))).to be == true
    expect([bits, MHL::BitString.new('0110')].uniq.size).to be == 1
  end

  it 'should be shown with its bits' do
    expect(bits.inspect).to be == '#<MHL::BitString 0110>'
  end

  it 'should be the genotype of the bitstring GA' do
    solver = MHL::GeneticAlgorithmSolver.new(
      population_size: 10, genotype_space_type: :bitstring,
      mutation_threshold: 0.5, recombination_threshold: 0.5,
      genotype_space_conf: { bitstring_length: 16 },
      exit_condition: ->(gen, _best) { gen >= 5 }, seed: 1
    )
    genotypes = []
    solver.solve(->(g) { genotypes << g; g.population(1) })
    expect(genotypes.size).to be == 50
    expect(genotypes.all? { |g| g.is_a?(MHL::BitString) && g.length == 16 }).to be == true
  end

  it 'should work with bit strings from a custom random_func' do
    # any class with to_i, length, [], []= and new(integer, length) works
    solver = MHL::GeneticAlgorithmSolver.new(
      population_size: 10, genotype_space_type: :bitstring,
      mutation_threshold: 0.5, recombination_threshold: 0.5,
      genotype_space_conf: { bitstring_length: 8, random_func: -> { MHL::BitString.new('00000000') } },
      exit_condition: ->(gen, _best) { gen >= 20 }, seed: 1
    )
    result = solver.solve(->(g) { g.population(1) })
    expect(result[:fitness]).to be > 0
  end
end
