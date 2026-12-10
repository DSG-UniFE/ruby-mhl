describe MHL::RealVectorGenotypeSpace do

  let :logger do
    l = Logger.new(STDERR)
    l.level = ENV['DEBUG'] ? :debug : :warn
    l
  end

  it 'should refuse to work with non-positive dimensions' do
    expect do
      MHL::RealVectorGenotypeSpace.new(
        {
          dimensions: -rand(100),
          recombination_type: :intermediate,
          # random_func: lambda { Array.new(2) { rand(20) } }
        },
        logger
      )
    end.to raise_exception(ArgumentError)
  end

  it 'should refuse to work with non- line or intermediate recombination' do
    expect do
      MHL::RealVectorGenotypeSpace.new(
        {
          dimensions: 2,
          recombination_type: :something,
        },
        logger
      )
    end.to raise_exception(ArgumentError)
  end

  with 'constraints' do
    it 'should enforce constraints on generation' do
      x1 =  rand(100); x2 = x1 + rand(200)
      y1 = -rand(100); y2 = y1 + rand(200)
      is = MHL::RealVectorGenotypeSpace.new(
        {
          dimensions: 2,
          recombination_type: :intermediate,
          constraints: [ { from: x1, to: x2 },
                         { from: y1, to: y2 } ],
        },
        logger
      )
      genotype = is.get_random
      expect(genotype.size).to be == 2
      expect(genotype[0]).to be >= x1
      expect(genotype[0]).to be <= x2
      expect(genotype[1]).to be >= y1
      expect(genotype[1]).to be <= y2
    end

    it 'should enforce constraints on reproduction' do
      x1 =  rand(100); x2 = x1 + rand(200)
      y1 = -rand(100); y2 = y1 + rand(200)
      is = MHL::RealVectorGenotypeSpace.new(
        {
          dimensions: 2,
          recombination_type: :intermediate,
          constraints: [ { from: x1, to: x2 },
                         { from: y1, to: y2 } ],
        },
        logger
      )
      g1 = { genotype: [ x1, y1 ] }
      g2 = { genotype: [ x2, y2 ] }
      a, b = is.reproduce_from(
        g1, g2,
        ERV::RandomVariable.new(distribution: :geometric,
                                args: { probability_of_success: 0.05 }),
        ERV::RandomVariable.new(distribution: :uniform,
                                args: { min_value: -0.25, max_value:  1.25 })
      )
      expect(a[:genotype][0]).to be >= x1
      expect(a[:genotype][0]).to be <= x2
      expect(b[:genotype][1]).to be >= y1
      expect(b[:genotype][1]).to be <= y2
    end
  end

end
