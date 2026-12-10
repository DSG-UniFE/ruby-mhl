describe MHL::GreyWolfSolver do
  let :constraints do
    { min: [-10.0, -10.0, -10.0], max: [10.0, 10.0, 10.0] }
  end

  # negative sphere function, with maximum 0 at the origin
  let :sphere do
    ->(x) { -x.sum { |v| v**2 } }
  end

  def make_solver(**opts)
    MHL::GreyWolfSolver.new(population_size: 20, dimensions: 3, iterations: 100,
                            constraints: constraints, seed: 1, **opts)
  end

  it 'should maximize the target function' do
    result = make_solver.solve(sphere)
    expect(result[:fitness]).to be > -0.001
    expect(result[:position].map(&:abs).max).to be < 0.05
  end

  it 'should find a maximum that is not at the origin' do
    peak = [3.0, -2.0, 5.0]
    result = make_solver.solve(->(x) { -x.zip(peak).sum { |v, p| (v - p)**2 } })
    result[:position].zip(peak).each do |v, p|
      expect(v).to be_within(0.05).of(p)
    end
  end

  it 'should return the position of the best fitness' do
    result = make_solver.solve(sphere)
    expect(sphere.call(result[:position])).to be == result[:fitness]
  end

  it 'should keep a non-decreasing history of the best fitness' do
    solver = make_solver(iterations: 20)
    solver.solve(sphere)
    expect(solver.fitness_history.size).to be == 21
    solver.fitness_history.each_cons(2) { |a, b| expect(b).to be >= a }

    # the history is reset by every run
    solver.solve(sphere)
    expect(solver.fitness_history.size).to be == 21
  end

  it 'should stop after the given iterations without an exit condition' do
    solver = make_solver(iterations: 10)
    solver.solve(sphere)
    expect(solver.evaluations).to be == 20 * 11
  end

  it 'should keep the wolves within the constraints' do
    min = [0.0, 0.0, 0.0]
    max = [1.0, 2.0, 3.0]
    positions = []
    func = ->(x) { positions << x; x.sum }
    make_solver(constraints: { min: min, max: max }, iterations: 20).solve(func)
    positions.each do |x|
      x.each_with_index do |v, i|
        expect(v).to be >= min[i]
        expect(v).to be <= max[i]
      end
    end
    # the maximum is at the upper corner
    expect(positions.max_by(&:sum)).to be == max
  end

  it 'should work without constraints' do
    solver = MHL::GreyWolfSolver.new(population_size: 20, dimensions: 2, iterations: 50, seed: 1)
    result = solver.solve(->(x) { -x.zip([0.5, 0.5]).sum { |v, p| (v - p)**2 } })
    expect(result[:position].size).to be == 2
    expect(result[:fitness]).to be > -0.001
  end

  it 'should take the number of dimensions from the constraints' do
    solver = MHL::GreyWolfSolver.new(population_size: 10, iterations: 5, constraints: constraints)
    expect(solver.solve(sphere)[:position].size).to be == 3
  end

  it 'should require the number of dimensions' do
    expect { MHL::GreyWolfSolver.new(population_size: 10) }.to raise_exception(ArgumentError)
  end

  it 'should accept an odd number of wolves' do
    solver = make_solver(population_size: 7, iterations: 5)
    solver.solve(sphere)
    expect(solver.evaluations).to be == 7 * 6
  end

  it 'should have 30 wolves by default' do
    solver = MHL::GreyWolfSolver.new(constraints: constraints, iterations: 2, seed: 1)
    solver.solve(sphere)
    expect(solver.evaluations).to be == 30 * 3
  end

  it 'should take the iterations from max_iterations' do
    solver = MHL::GreyWolfSolver.new(population_size: 10, constraints: constraints,
                                     max_iterations: 8, seed: 1)
    solver.solve(sphere)
    expect(solver.fitness_history.size).to be == 9
  end

  it 'should stop at the first of max_iterations and the exit condition' do
    solver = make_solver(max_iterations: 5, exit_condition: ->(iter, _) { iter >= 50 })
    solver.solve(sphere)
    expect(solver.fitness_history.size).to be == 6
    solver = make_solver(max_iterations: 50, exit_condition: ->(iter, _) { iter >= 5 })
    solver.solve(sphere)
    expect(solver.fitness_history.size).to be == 6
  end

  it 'should require at least 4 wolves' do
    expect { make_solver(population_size: 2) }.to raise_exception(ArgumentError)
  end

  with '#find_alpha_beta_delta' do
    it 'should select the three wolves with the highest fitness' do
      expect(make_solver.find_alpha_beta_delta([1.0, 5.0, 3.0, 4.0, 2.0])).to be == [1, 3, 2]
    end

    it 'should select three distinct wolves with equal fitness values' do
      expect(make_solver.find_alpha_beta_delta([2.0, 7.0, 7.0, 7.0, 1.0])).to be == [1, 2, 3]
      expect(make_solver.find_alpha_beta_delta([3.0, 3.0, 3.0, 3.0])).to be == [0, 1, 2]
      expect(make_solver.find_alpha_beta_delta([9.0, 1.0, 1.0, 0.0])).to be == [0, 1, 2]
    end
  end

  it 'should keep the old name of initialize_population' do
    solver = make_solver
    expect(solver.initialize_poupulation.size).to be == 20
  end
end
