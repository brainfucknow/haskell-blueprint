import CiCdGenerator from 'generator-jhipster/generators/ci-cd';

export default class extends CiCdGenerator {
  constructor(args, opts, features) {
    super(args, opts, {
      ...features,

      sbsBlueprint: true,
    });
  }

  get [CiCdGenerator.WRITING]() {
    return this.asWritingTaskGroup({
      async writingTemplateTask({ application }) {
        await this.writeFiles({
          sections: {
            files: [{ templates: ['template-file-ci-cd'] }],
          },
          context: application,
        });
      },
    });
  }
}
