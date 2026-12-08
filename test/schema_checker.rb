# frozen_string_literal: true

# Checks a document against the subset of JSON Schema that schema.json uses.
class SchemaChecker
  TYPES = {
    "object" => [Hash],
    "array" => [Array],
    "string" => [String],
    "integer" => [Integer],
    "number" => [Integer, Float],
    "null" => [NilClass]
  }.freeze

  def initialize(schema)
    @schema = schema
  end

  def errors(document)
    check(document, @schema, "$")
  end

  private

  def check(value, schema, path)
    schema = @schema["$defs"].fetch(schema["$ref"].split("/").last).merge(schema) if schema["$ref"]

    if schema.key?("const") && value != schema["const"]
      return ["#{path} is not #{schema['const'].inspect}"]
    end
    if schema["type"] && Array(schema["type"]).none? { |type| TYPES.fetch(type).any? { |type_class| value.is_a?(type_class) } }
      return ["#{path} is not of type #{schema['type']}"]
    end

    case value
    when Hash then check_object(value, schema, path)
    when Array then check_array(value, schema, path)
    when String then schema["maxLength"] && value.size > schema["maxLength"] ? ["#{path} is longer than #{schema['maxLength']} characters"] : []
    else []
    end
  end

  def check_object(object, schema, path)
    properties = schema.fetch("properties", {})
    missing = schema.fetch("required", []) - object.keys
    unknown = schema["additionalProperties"] == false ? object.keys - properties.keys : []

    missing.map { |key| "#{path}.#{key} is missing" } +
      unknown.map { |key| "#{path}.#{key} is not allowed" } +
      object.flat_map { |key, value| properties[key] ? check(value, properties[key], "#{path}.#{key}") : [] }
  end

  def check_array(array, schema, path)
    size_errors = []
    size_errors << "#{path} has fewer than #{schema['minItems']} items" if schema["minItems"] && array.size < schema["minItems"]
    size_errors << "#{path} has more than #{schema['maxItems']} items" if schema["maxItems"] && array.size > schema["maxItems"]

    size_errors + array.each_with_index.flat_map { |item, index| check(item, schema.fetch("items", {}), "#{path}[#{index}]") }
  end
end
