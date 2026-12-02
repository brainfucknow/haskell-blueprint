import { SERVER_DIR } from '../servant-constants.js';

const entityBlock = block => ({
  path: SERVER_DIR,
  renameTo: (data, file) => `${SERVER_DIR}${file.replace('_entity_', data.hs.type)}`,
  ...block,
});

/** Files written once per entity. */
export const entityFiles = {
  entity: [
    entityBlock({
      templates: [
        'models/_entity_.persistentmodels',
        'src/App/Domain/_entity_.hs',
        'src/App/Repository/_entity_.hs',
        'src/App/Web/Rest/_entity_.hs',
        'test/App/Web/Rest/_entity_Spec.hs',
      ],
    }),
  ],
  service: [
    entityBlock({
      condition: data => data.hs.withService,
      templates: ['src/App/Service/_entity_.hs'],
    }),
  ],
  dto: [
    entityBlock({
      condition: data => data.hs.withDto,
      templates: ['src/App/Service/Dto/_entity_DTO.hs', 'src/App/Service/Mapper/_entity_Mapper.hs'],
    }),
  ],
};

export const enumFiles = {
  enum: [
    {
      path: SERVER_DIR,
      renameTo: (data, file) => `${SERVER_DIR}${file.replace('_enum_', data.enumType)}`,
      templates: ['src/App/Enum/_enum_.hs'],
    },
  ],
};
