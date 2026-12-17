# frozen_string_literal: true

require_relative "keela/version"
require_relative "keela/configuration"
require_relative "keela/config_file"
require_relative "keela/source"
require_relative "keela/heredoc"
require_relative "keela/strategy"
require_relative "keela/strategies/methods"
require_relative "keela/strategies/scopes"
require_relative "keela/strategies/constants"
require_relative "keela/strategies/delegations"
require_relative "keela/strategies/attributes"
require_relative "keela/strategies/i18n_keys"
require_relative "keela/strategies/partials"
require_relative "keela/reporter"
require_relative "keela/baseline"
require_relative "keela/scanner"
require_relative "keela/exclusion_validator"
require_relative "keela/exclusion_normalizer"
require_relative "keela/formatters"

module Keela
  class Error < StandardError; end
  class ConfigurationError < Error; end

  class << self
    attr_writer :configuration

    def configuration
      @configuration ||= Configuration.new
    end

    def configure
      yield(configuration)
    end

    def reset_configuration!
      @configuration = Configuration.new
    end
  end
end
