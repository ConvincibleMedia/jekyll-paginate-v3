# frozen_string_literal: true

module Jekyll
module Plugins
module PaginateV3
module Query

# Filter-formatting helpers used for human-readable diagnostics.
# Structure: filter trees are traversed and rendered into concise
# textual expressions for logging and debugging output.
class Filter

	private

	# Renders a normalised filter tree to readable text for diagnostics.
	def filter_to_s_internal(filter)
		join_mode = filter['join'] || 'or'

		include_fragments = filter['include'].map { |entry| filter_definition_to_s(entry) }
		include_text = include_fragments.empty? ? 'true' : include_fragments.join(" #{join_mode} ")

		exclude_fragments = filter['exclude'].map { |entry| filter_definition_to_s(entry) }
		return include_text if exclude_fragments.empty?

		exclude_text = exclude_fragments.join(" #{join_mode} ")
		"(#{include_text}) and not (#{exclude_text})"
	end

	# Renders one filter definition node.
	def filter_definition_to_s(definition)
		return "(#{filter_to_s_internal(definition)})" if group_definition?(definition)
		return exists_definition_to_s(definition) if exists_definition?(definition)
		return scalar_definition_to_s(definition) if scalar_definition?(definition)
		return range_definition_to_s(definition) if range_definition?(definition)

		'[invalid]'
	end

	# Renders an `exists` definition node.
	def exists_definition_to_s(definition)
		description = definition['type'].nil? ? definition['exists'].to_s : "#{definition['exists']} #{definition['type']}"
		"exists #{description} (#{definition_split_text(definition)})"
	end

	# Renders a scalar `match` definition node.
	def scalar_definition_to_s(definition)
		mode_text = definition['mode'] == 'first' ? "first:#{definition['first']}" : definition['mode']
		"match #{definition['match']} (#{mode_text}, #{definition_split_text(definition)})"
	end

	# Renders a range definition node.
	def range_definition_to_s(definition)
		target_suffix = definition['target'] == 'length' ? ' length' : ''
		if definition.key?('min') && definition.key?('max')
			"#{definition['min']} to #{definition['max']}#{target_suffix} (#{definition['mode']})"
		elsif definition.key?('min')
			"#{definition['min']} or more#{target_suffix} (#{definition['mode']})"
		else
			"#{definition['max']} or less#{target_suffix} (#{definition['mode']})"
		end
	end

	# Renders the split option of one definition node.
	def definition_split_text(definition)
		definition['split'] == false ? 'split:false' : "split:'#{definition['split']}'"
	end

	# Detects normalised group nodes.
	def group_definition?(definition)
		definition.is_a?(Hash) && definition.key?('include') && definition.key?('exclude') && definition.key?('join')
	end

	# Detects normalised scalar nodes.
	def scalar_definition?(definition)
		definition.is_a?(Hash) && definition.key?('match') && definition.key?('mode') && definition.key?('split')
	end

	# Detects normalised exists nodes.
	def exists_definition?(definition)
		definition.is_a?(Hash) && definition.key?('exists') && definition.key?('type') && definition.key?('split')
	end

	# Detects normalised range nodes.
	def range_definition?(definition)
		definition.is_a?(Hash) && definition.key?('target') && definition.key?('split') && (definition.key?('min') || definition.key?('max'))
	end
end

end
end
end
end
