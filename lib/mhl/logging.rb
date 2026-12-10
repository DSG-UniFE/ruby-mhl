require 'logger'

module MHL
  # Logger configuration shared by the solvers.
  module Logging
    private

    # Sets @logger and @quiet from the solver options:
    # * logger: a Logger, or :stdout or :stderr for a new Logger writing there
    #   (default: no logging);
    # * log_level: the level of the logger (e.g., :info or Logger::INFO);
    # * quiet: if true, the solver does not log its progress.
    def setup_logger(opts)
      @logger = case opts[:logger]
                when :stdout then Logger.new($stdout)
                when :stderr then Logger.new($stderr)
                else opts[:logger]
                end
      @logger.level = opts[:log_level] if @logger && opts[:log_level]
      @quiet = opts[:quiet]
    end
  end
end
